{- | The diagnostics of the conflicts Git leaves in the files of a book (root
ADR 0853): G01104 where a conflict is text, and G01105 where it may be code
that shows one.
-}
module Golem.Parser.Conflict
  ( sourceConflicts,
    textConflict,
    codeConflict,
    isTextConflict,
  )
where

import Data.List (isPrefixOf)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Golem.Parser.CST
import Golem.Syntax
import Golem.Syntax.Conflict

-- | G01104, an error in every profile.
textConflict :: FileId -> ConflictRegion -> Diagnostic
textConflict = conflictDiagnostic "G01104" Error "Git の衝突の跡が残っています。残す文を決めて、<<<<<<< から >>>>>>> までの印の行を消してください"

-- | G01105, a warning in dev and an error in prod ('profileDependentCodes').
codeConflict :: FileId -> ConflictRegion -> Diagnostic
codeConflict = conflictDiagnostic "G01105" Warning "コードの中に Git の衝突の跡があります。跡なら印の行を消し、見せるための例なら conflict-example=true を書いてください"

-- | At the line that opens, with the line that closes as the related position.
conflictDiagnostic :: Text -> Severity -> Text -> FileId -> ConflictRegion -> Diagnostic
conflictDiagnostic code severity message fid region =
  (diagnostic code severity (at crOpen) message) {diagRelated = [(at crClose, "ここまでが衝突の跡です")]}
  where
    at end = uncurry (mkSpan fid) (end region)

isTextConflict :: Diagnostic -> Bool
isTextConflict = (== DiagnosticCode "G01104") . diagCode

{- | The conflicts of a manuscript, given with its CST: one inside the lines of one
code block is G01105, or nothing where the block has conflict-example=true;
any other is G01104.
-}
sourceConflicts :: FileId -> Text -> Node -> [Diagnostic]
sourceConflicts fid src root = case conflictRegions src of
  [] -> []
  regions -> concatMap found regions
  where
    blocks = codeBodies root
    found region = case [cbExample b | b <- blocks, cbStart b <= fst (crOpen region), snd (crClose region) <= cbEnd b] of
      [] -> [textConflict fid region]
      example : _ -> [codeConflict fid region | not example]

-- | The lines of a code block, without those of its fences.
data CodeBody = CodeBody
  { cbStart :: !Int,
    cbEnd :: !Int,
    -- | whether it has conflict-example=true
    cbExample :: !Bool
  }

{- | The code blocks that are set as code: not a formula nor a drawing after
a @math, whose lines are the commands that draw it, as those between $$ are.
-}
codeBodies :: Node -> [CodeBody]
codeBodies = walk False 0
  where
    walk afterMath start n
      | nodeKind n == NCodeBlock = [b | not (afterMath && language n `elem` drawn), Just b <- [codeBody start n]]
      | otherwise =
          let math = nodeKind n == NAttributed && mathRow n
           in concat [walk math offset c | ChildNode offset _ c <- indexedChildrenAt start n]
    -- the languages that @math reads (root ADR 0784)
    drawn = [Nothing, Just "tex", Just "math", Just "tikz"]
    language n = listToMaybe [t | ElemToken (Token KWord t) <- nodeChildren n]

{- | Whether @math is among the commands that take the block after them: those
after the last command with a body of its own.
-}
mathRow :: Node -> Bool
mathRow n = "math" `elem` map name (takeWhile (not . hasBody) (reverse [c | ElemNode c <- nodeChildren n, nodeKind c == NBlockCommand]))
  where
    name c = mconcat (take 1 [t | ElemToken (Token KIdent t) <- nodeChildren c])
    hasBody c = or [True | ElemNode b <- nodeChildren c, nodeKind b == NCommandBody]

codeBody :: Int -> Node -> Maybe CodeBody
codeBody start n = case [(offset, offset + elementWidth (ElemToken t)) | ChildToken offset t <- indexedChildrenAt start n, tokKind t == KCodeText] of
  [] -> Nothing
  ranges@((from, _) : _) -> Just (CodeBody from (maximum (map snd ranges)) example)
  where
    -- the last one written, as the evaluation reads the arguments
    example = case [v | ElemNode a <- reverse (nodeChildren n), nodeKind a == NKeywordArgument, Just v <- [exampleValue (tokens a)]] of
      v : _ -> v `elem` ["true", "\"true\""]
      [] -> False
    exampleValue ts
      | [Token KWord "conflict-example", Token KEquals "="] `isPrefixOf` ts = Just (foldMap tokText (drop 2 ts))
      | otherwise = Nothing
