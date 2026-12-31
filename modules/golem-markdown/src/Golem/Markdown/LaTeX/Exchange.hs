{- | What golem and the wasm module of golem import latex say to each other
(root ADR 0883): the manuscript on the way in, and the import on the way out.
The answer comes from a module that is not trusted, so 'acceptAnswer' looks
at all of it before anything is written.
-}
module Golem.Markdown.LaTeX.Exchange
  ( Request (..),
    encodeRequest,
    decodeRequest,
    encodeFile,
    decodeFile,
    encodeAnswer,
    acceptAnswer,
    largestSource,
  )
where

import Control.Monad (forM, forM_, replicateM, unless, when)
import Data.Bits (shiftL, (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder (Builder)
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32)
import Golem.Markdown.Command (blockNames, inlineNames)
import Golem.Markdown.Convert
import Golem.Parser (parseAst)
import Golem.Parser.AST
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..), Severity (..), diagnostic, hasErrors)
import Golem.Syntax.Span (FileId (..), SrcSpan (..), mkSpan)

-- | A manuscript to convert: how it is named, the alternative texts of its figures, and its bytes.
data Request = Request
  { reName :: !Text,
    reFigureAlts :: ![Text],
    reBytes :: !ByteString
  }
  deriving stock (Eq, Show)

encodeRequest :: Request -> ByteString
encodeRequest r = built (putText (reName r) <> putList putText (reFigureAlts r) <> B.byteString (reBytes r))

decodeRequest :: ByteString -> Maybe Request
decodeRequest bytes = do
  ((name, figureAlts), rest) <- runGet ((,) <$> getText <*> getList getText) bytes
  pure (Request name figureAlts rest)

-- | A file that the module asked for, as a kind and bytes.
encodeFile :: LatexFile -> (Word32, ByteString)
encodeFile = \case
  LatexFile bytes -> (0, bytes)
  LatexFileMissing -> (1, "")
  LatexFileOutside -> (2, "")
  LatexFileTooLarge -> (3, "")
  LatexFileWithheld size -> (4, built (putInt size))

decodeFile :: Word32 -> ByteString -> Maybe LatexFile
decodeFile kind bytes = case kind of
  0 -> Just (LatexFile bytes)
  1 -> Just LatexFileMissing
  2 -> Just LatexFileOutside
  3 -> Just LatexFileTooLarge
  4 -> LatexFileWithheld . fst <$> runGet getInt bytes
  _ -> Nothing

{- | An import that read the file 0 as the manuscript. The files go by their
names alone, since golem has them, and the diagnostics of a source are its
warnings. What became of each byte is for the tests, and stays in the module.
-}
encodeAnswer :: LatexImport -> ByteString
encodeAnswer r =
  built $
    putList (putText . fst) (liFiles r)
      <> case liSource r of
        Nothing -> B.word8 0 <> putList putStop (liDiagnostics r)
        Just source -> B.word8 1 <> putBytes source <> putList putWarning (liWarnings r) <> putList putTheorem (liTheorems r)
  where
    putStop d = putText (codeOf d) <> putInt (fileOf d) <> putInt (spanStart (diagSpan d)) <> putInt (spanEnd (diagSpan d)) <> putText (diagMessage d)
    fileOf d = let FileId n = spanFile (diagSpan d) in n
    codeOf Diagnostic {diagCode = DiagnosticCode code} = code

    putWarning w = putText (cwCode w) <> putInt (cwFile w) <> putSpan (cwSource w) <> putSpan (cwOutput w) <> putText (cwReason w) <> putList putText (maybe [] pure (cwName w))
    putSpan (ByteSpan from to) = putInt from <> putInt to

    putTheorem t =
      foldMap putText [ltEnvironment t, ltStyle t, ltName t, ltGroup t]
        <> foldMap (putInt . fromEnum) [ltNumbered t, ltUsed t]
        <> foldMap putInt [fst (ltAt t), snd (ltAt t), ltEnd t]
        <> putList putText (ltRemarks t)

{- | The import that an answer says, for the files that golem handed over, by
their names, the manuscript being the first; or what is wrong with it.
-}
acceptAnswer :: FileId -> (Text, ByteString) -> Map Text ByteString -> ByteString -> Either Text LatexImport
acceptAnswer fid input@(inputName, _) given bytes = case runGet getAnswer bytes of
  Just (answer, rest) | BS.null rest -> answer
  _ -> Left "答えの形"
  where
    getAnswer = do
      names <- getList getText
      converted <- getByte
      case converted of
        0 -> do
          stops <- getList ((,,) <$> getText <*> getPlace <*> getText)
          pure $ do
            files <- known names
            errors <- forM stops $ \(code, place, message) -> do
              unless (code `Set.member` stopCodes) (Left ("エラーのコード " <> code))
              at <- within files place
              pure (diagnostic code Error at message)
            when (null errors) (Left "理由のない停止")
            pure (LatexImport Nothing [] errors files [] [])
        1 -> do
          source <- getBytes
          warnings <- getList getWarning
          theorems <- getList getTheorem
          pure $ do
            files <- known names
            acceptSource source
            forM_ warnings $ \w -> do
              unless (cwCode w `Set.member` warningCodes) (Left ("警告のコード " <> cwCode w))
              _ <- within files (cwFile w, cwSource w)
              unless (inside (BS.length source) (cwOutput w)) (Left "警告の出力の位置")
            forM_ theorems $ \t -> do
              _ <- within files (fst (ltAt t), ByteSpan (snd (ltAt t)) (ltEnd t))
              unless (all styleName [ltStyle t, ltGroup t]) (Left ("段落スタイルの名前 " <> ltStyle t))
            pure (LatexImport (Just source) warnings (map (warningToDiagnostic fid) warnings) files [] theorems)
        _ -> pure (Left "答えの種類")

    known = \case
      name : others | name == inputName -> (input :) <$> forM others (\other -> maybe (Left "渡していないファイル") (Right . (,) other) (Map.lookup other given))
      _ -> Left "渡していないファイル"

    within files (file, sp) = case drop file files of
      (_, content) : _ | file >= 0, inside (BS.length content) sp -> Right (mkSpan (fileBeside fid file) (byteSpanStart sp) (byteSpanEnd sp))
      _ -> Left "位置"

    inside size (ByteSpan from to) = 0 <= from && from <= to && to <= size

    getPlace = (,) <$> getInt <*> getSpan
    getSpan = ByteSpan <$> getInt <*> getInt
    getWarning = ConversionWarning <$> getText <*> getInt <*> getSpan <*> getSpan <*> getText <*> (firstOf <$> getList getText)
    firstOf = \case
      name : _ -> Just name
      [] -> Nothing
    getTheorem = do
      environment <- getText
      style <- getText
      name <- getText
      group <- getText
      numbered <- getInt
      used <- getInt
      file <- getInt
      from <- getInt
      to <- getInt
      remarks <- getList getText
      pure
        LatexTheorem
          { ltEnvironment = environment,
            ltStyle = style,
            ltName = name,
            ltNumbered = numbered /= 0,
            ltGroup = group,
            ltUsed = used /= 0,
            ltAt = (file, from),
            ltEnd = to,
            ltRemarks = remarks
          }

-- | The codes of the warnings of an import of LaTeX, and those of the errors that stop it.
warningCodes, stopCodes :: Set Text
warningCodes = Set.fromList ["G10007", "G10100", "G10101", "G10102", "G10103", "G10104", "G10105", "G10106", "G10107"]
stopCodes = Set.fromList ["G10001", "G10108"]

-- | A name that a table of TOML and a line of @\@style@ have as it is.
styleName :: Text -> Bool
styleName name = not (T.null name) && T.all (`elem` ('-' : ['a' .. 'z'] <> ['0' .. '9'])) name

-- | The most bytes of a source: four times the text of a manuscript that is expanded.
largestSource :: Int
largestSource = 4 * largestText

-- | A source that the parser reads without an error, with no command but those that the conversion writes.
acceptSource :: ByteString -> Either Text ()
acceptSource source
  | BS.length source > largestSource = Left ".gm の大きさ"
  | otherwise = do
      text <- either (const (Left ".gm の文字コード")) Right (TE.decodeUtf8' source)
      let (file, _, ds) = parseAst (FileId 0) text
      when (hasErrors ds) (Left ".gm の構文")
      maybe (Right ()) (Left . (".gm の命令 " <>)) (foreignCommand file)

{- | The first command of a source that the conversion does not write. An
expression and a setting of a variable are none that it writes.
-}
foreignCommand :: File -> Maybe Text
foreignCommand = firstJust located . fileBlocks
  where
    firstJust f = foldr (\x other -> maybe other Just (f x)) Nothing

    located (Located _ value) = case value of
      Paragraph is -> inlines is
      Separator _ -> Nothing
      Heading _ is -> inlines is
      BulletList items -> firstJust blocks items
      OrderedList items -> firstJust blocks items
      DefList groups -> firstJust (\g -> firstJust inlines (dgTerms g) `orElse` firstJust blocks (dgDefs g)) groups
      Table _ header rows -> firstJust inlines (header : concat rows)
      CodeBlock _ args _ -> arguments args
      SetVar _ _ -> Just "@set"
      BlockCommand (Located _ name) args text inner
        | name `Set.notMember` blockNames -> Just ("@" <> name)
        | otherwise -> arguments args `orElse` (inlines . locValue =<< text) `orElse` blocks inner
      Attributed attributes target -> blocks attributes `orElse` (located =<< target)
      Fenced _ inner -> blocks inner
      Quoted inner -> blocks inner
      ProseFence inner -> blocks inner
      ErrorBlock -> Just "?"

    blocks = firstJust located
    inlines = firstJust (inline . locValue)
    orElse a b = maybe b Just a

    inline = \case
      Command (Located _ name) args slots
        | name `Set.notMember` inlineNames -> Just ("[" <> name <> "]")
        | otherwise -> arguments args `orElse` firstJust inlines slots
      Expr _ -> Just "${}"
      ErrorInline -> Just "?"
      Text _ -> Nothing
      Escaped _ -> Nothing
      SoftBreak -> Nothing
      HardBreak -> Nothing
      ProofComment _ -> Nothing
      MathInline _ -> Nothing
      TikzInline {} -> Nothing

    arguments = firstJust $ \(Located _ argument) -> case argument of
      Positional value -> argumentValue value
      Keyword _ value -> argumentValue value
      SplatPositional _ -> Just "${}"
      SplatKeyword _ -> Just "${}"

    argumentValue = \case
      Word _ -> Nothing
      StringLit _ -> Nothing
      ExprArg _ -> Just "${}"
      CommandArg (Located _ i) -> inline i
      CaptionArg is -> inlines is
      ProseArg value is _ -> argumentValue value `orElse` inlines is

-- ------------------------------------------------------------ bytes

built :: Builder -> ByteString
built = BL.toStrict . B.toLazyByteString

putInt :: Int -> Builder
putInt = B.word32LE . fromIntegral

putBytes :: ByteString -> Builder
putBytes bytes = putInt (BS.length bytes) <> B.byteString bytes

putText :: Text -> Builder
putText = putBytes . TE.encodeUtf8

putList :: (a -> Builder) -> [a] -> Builder
putList put xs = putInt (length xs) <> foldMap put xs

-- | A reader of bytes that fails where they end, or are no text.
newtype Get a = Get {runGet :: ByteString -> Maybe (a, ByteString)}

instance Functor Get where
  fmap f (Get g) = Get (\bytes -> case g bytes of Just (a, rest) -> Just (f a, rest); Nothing -> Nothing)

instance Applicative Get where
  pure a = Get (\bytes -> Just (a, bytes))
  Get f <*> Get g = Get $ \bytes -> do
    (h, rest) <- f bytes
    (a, rest') <- g rest
    pure (h a, rest')

instance Monad Get where
  Get g >>= f = Get $ \bytes -> do
    (a, rest) <- g bytes
    runGet (f a) rest

getSome :: Int -> Get ByteString
getSome n = Get (\bytes -> if BS.length bytes >= n then Just (BS.splitAt n bytes) else Nothing)

getByte :: Get Int
getByte = fromIntegral . BS.head <$> getSome 1

getInt :: Get Int
getInt = BS.foldr' (\b n -> n `shiftL` 8 .|. fromIntegral b) 0 <$> getSome 4

getBytes :: Get ByteString
getBytes = getSome =<< getInt

getText :: Get Text
getText = getBytes >>= \bytes -> Get (\rest -> either (const Nothing) (\t -> Just (t, rest)) (TE.decodeUtf8' bytes))

getList :: Get a -> Get [a]
getList get = getInt >>= \n -> replicateM n get
