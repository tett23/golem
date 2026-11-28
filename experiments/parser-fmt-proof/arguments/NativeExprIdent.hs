{-# LANGUAGE OverloadedStrings #-}

import qualified Data.Aeson as J
import qualified Data.ByteString.Lazy.Char8 as B
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import qualified Golem.Parser as P
import qualified Golem.Parser.AST as A
import qualified Golem.Parser.CST as C
import Golem.Syntax (FileId (..))
import System.Environment (getArgs)

idents :: C.Node -> [T.Text]
idents node = concatMap item (C.nodeChildren node)
  where
    item (C.ElemToken (C.Token C.KIdent text)) = [text]
    item (C.ElemNode child) = idents child
    item _ = []

variableTexts :: C.Node -> [T.Text]
variableTexts node =
  [C.render node | C.nodeKind node == C.NVarExpr]
    <> concat [variableTexts child | C.ElemNode child <- C.nodeChildren node]

main :: IO ()
main = do
  [file] <- getArgs
  source <- TIO.readFile file
  let (A.File _ blocks, tree, diagnostics) = P.parseAst (FileId 0) source
  if null diagnostics then pure () else error (show diagnostics)
  case (blocks, variableTexts tree) of
    ([A.Located _ (A.Paragraph [A.Located _ (A.Expr (A.Located _ (A.EVar names)))])], [rendered]) ->
      B.putStrLn (J.encode (J.object ["cst" J..= idents tree, "ast" J..= names, "rendered" J..= rendered]))
    _ -> error (show blocks)
