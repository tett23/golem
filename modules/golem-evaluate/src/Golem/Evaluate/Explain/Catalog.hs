{- | The form of the documents of docs/diagnostics/, the explanations of
the diagnostic codes (golem-cli ADR 0005): docs/diagnostics/diagnostics.md
holds the rules and no section, and each other document holds the sections
of one stage, named by 'partFile'. A module of its own, which the tests of
golem-driver use to check the form of the documents (docs/adr/0203).

A document is read line by line; only the lines that start with @## @,
@### @, @- 重大度: @ and @- 状態: @ (outside fenced code blocks) carry the
structure, so no Markdown parser is needed.
-}
module Golem.Evaluate.Explain.Catalog
  ( Status (..),
    Explanation (..),
    parseCatalog,
    partFile,
  )
where

import Control.Monad (foldM_, unless, when)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Syntax.Diagnostic (isCodeShape)
import System.FilePath (takeFileName)

-- | Whether a code is still emitted or has been retired (it is never reused).
data Status = InUse | Retired
  deriving stock (Eq, Show)

-- | One section of a document of docs/diagnostics/.
data Explanation = Explanation
  { -- | such as @G07001@
    exCode :: !Text,
    -- | the paragraph after the heading
    exTitle :: !Text,
    exStatus :: !Status,
    -- | from the @## G07001@ line up to the next @## @ line, without the blank lines at the end
    exBody :: !Text
  }
  deriving stock (Eq, Show)

-- | The values of @- 重大度: @.
severities :: [Text]
severities = ["エラー", "警告", "dev では警告、prod ではエラー", "お知らせ", "情報"]

{- | One of 'severities', or a severity the preflight rules decide, with
the default of print after it (golem-cli ADR 0006).
-}
validSeverity :: Text -> Bool
validSeverity s = s `elem` severities || preflightSeverity `T.isPrefixOf` s

-- | The severity of the codes of golem preflight that the rules decide.
preflightSeverity :: Text
preflightSeverity = "プリフライトの設定による"

-- | A line with its number, counted from 1.
type Numbered = (Int, Text)

{- | The document of docs/diagnostics/ that holds the section of a code:
@02.md@ for @G02003@, @e05.md@ for @E05108@.
-}
partFile :: Text -> FilePath
partFile code = case T.uncons code of
  Just ('E', rest) -> "e" <> T.unpack (T.take 2 rest) <> ".md"
  _ -> T.unpack (T.take 2 (T.drop 1 code)) <> ".md"

{- | Checks every rule of the form of a section (heading, title, severity,
status, the three subsections in order, ascending codes without
duplicates, each code in the document of its stage) in the document at the
path, and returns the first broken rule with the path and its line number.
-}
parseCatalog :: FilePath -> Text -> Either Text [Explanation]
parseCatalog path doc = do
  let numbered = zip [1 ..] (T.lines doc)
      headings = [(n, l) | (n, l, False) <- withFence numbered, "## " `T.isPrefixOf` l]
      sections = splitSections numbered headings
  explanations <- mapM (section path) sections
  mapM_ inItsFile (zip (map fst sections) explanations)
  foldM_ ascending Nothing (zip (map fst sections) explanations)
  pure explanations
  where
    at = atLine path
    inItsFile (n, e) =
      unless (partFile (exCode e) == takeFileName path) $
        Left (at n (exCode e <> " の節は docs/diagnostics/" <> T.pack (partFile (exCode e)) <> " に置きます"))
    ascending prev (n, e) = case prev of
      Just p
        | exCode e == p -> Left (at n (exCode e <> " が二度あります"))
        | exCode e < p -> Left (at n (exCode e <> " が " <> p <> " より後にあります。節はコードの昇順に並べます"))
      _ -> pure (Just (exCode e))

{- | The sections: from each @## @ line after the preamble to the next. The
preamble is everything before the first heading that is a code; its own
headings (such as the table of the code ranges) are not sections.
-}
splitSections :: [Numbered] -> [Numbered] -> [(Int, [Numbered])]
splitSections numbered headings =
  let starts = map fst (dropWhile (not . isCodeHeading . snd) headings)
      ends = drop 1 starts <> [maxBound]
   in [(s, [x | x@(n, _) <- numbered, n >= s, n < e]) | (s, e) <- zip starts ends]

isCodeHeading :: Text -> Bool
isCodeHeading l = maybe False isCode (T.stripPrefix "## " l)

-- | A code: @G@ or @E@ (the codes of .emet, docs/adr/0160) and five digits.
isCode :: Text -> Bool
isCode = isCodeShape

-- | Each line with whether it is inside a fenced code block.
withFence :: [Numbered] -> [(Int, Text, Bool)]
withFence = go False
  where
    go _ [] = []
    go inside ((n, l) : rest)
      | "```" `T.isPrefixOf` l = (n, l, True) : go (not inside) rest
      | otherwise = (n, l, inside) : go inside rest

atLine :: FilePath -> Int -> Text -> Text
atLine path n msg = T.pack path <> " の " <> T.pack (show n) <> " 行目: " <> msg

section :: FilePath -> (Int, [Numbered]) -> Either Text Explanation
section path (h, ls) = do
  let heading = maybe "" snd (safeHead ls)
  code <- maybe (Left (at h "見出しは ## とコードだけにします")) Right (T.stripPrefix "## " heading >>= \c -> if isCode c then Just c else Nothing)
  let rest = drop 1 ls
      structural = [(n, l) | (n, l, False) <- withFence rest]
      subHeadings = [(n, T.drop 4 l) | (n, l) <- structural, "### " `T.isPrefixOf` l]
      firstSub = maybe maxBound fst (safeHead subHeadings)
      header = [(n, l) | (n, l) <- rest, n < firstSub]
  title <- titleOf path code h header
  severity <- field path code h "重大度" header
  unless (validSeverity (snd severity)) $
    Left (at (fst severity) ("重大度は " <> T.intercalate "、" (severities <> [preflightSeverity <> "（…）"]) <> " のいずれかにします: " <> snd severity))
  (sn, statusText) <- field path code h "状態" header
  status <- case statusText of
    "使用中" -> Right InUse
    "廃止" -> Right Retired
    other -> Left (at sn ("状態は 使用中 か 廃止 にします: " <> other))
  let names = map snd subHeadings
      full = ["意味", "主な原因", "直し方"]
      expected = case status of
        InUse -> [full]
        Retired -> [full, ["意味", "直し方"]]
  unless (names `elem` expected) $
    Left (at h (code <> " の小見出しは " <> T.intercalate "、" (map ("### " <>) full) <> " をこの順に置きます" <> retiredNote status))
  mapM_ (nonEmpty path rest subHeadings) subHeadings
  pure
    Explanation
      { exCode = code,
        exTitle = title,
        exStatus = status,
        exBody = T.intercalate "\n" (map snd (dropTrailingBlank ls))
      }
  where
    at = atLine path
    retiredNote = \case
      Retired -> "（廃止したコードは ### 主な原因 を省けます）"
      InUse -> ""

-- | The paragraph after the heading.
titleOf :: FilePath -> Text -> Int -> [Numbered] -> Either Text Text
titleOf path code h header =
  case dropWhile (T.null . T.strip . snd) header of
    (n, l) : more
      | isParagraph l ->
          pure (T.concat (map (T.strip . snd) ((n, l) : takeWhile (\(_, x) -> not (T.null (T.strip x)) && isParagraph x) more)))
    _ -> Left (atLine path h (code <> " の見出しの次に、一行の題の段落を書きます"))
  where
    isParagraph l = not (any (`T.isPrefixOf` l) ["- ", "#", "```", "|"])

-- | The value of the one line @- name: value@ of the header.
field :: FilePath -> Text -> Int -> Text -> [Numbered] -> Either Text Numbered
field path code h name header =
  case mapMaybe (\(n, l) -> (,) n . T.strip <$> T.stripPrefix ("- " <> name <> ": ") l) header of
    [x] -> pure x
    [] -> Left (atLine path h (code <> " に - " <> name <> ": の行がありません"))
    _ : (n, _) : _ -> Left (atLine path n (code <> " に - " <> name <> ": の行が二つあります"))

-- | A subsection has at least one line that is not blank.
nonEmpty :: FilePath -> [Numbered] -> [(Int, Text)] -> (Int, Text) -> Either Text ()
nonEmpty path rest subHeadings (n, name) = do
  let next = case dropWhile ((<= n) . fst) subHeadings of
        (m, _) : _ -> m
        [] -> maxBound
      content = [l | (k, l) <- rest, k > n, k < next, not (T.null (T.strip l))]
  when (null content) $ Left (atLine path n ("### " <> name <> " が空です"))

dropTrailingBlank :: [Numbered] -> [Numbered]
dropTrailingBlank = reverse . dropWhile (T.null . T.strip . snd) . reverse

safeHead :: [a] -> Maybe a
safeHead = \case
  x : _ -> Just x
  [] -> Nothing
