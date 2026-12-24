{-# LANGUAGE GADTs #-}

-- | Human-readable and AI-structured JSON help for golem (root ADR 0737).
module Golem.Cli.Help
  ( HelpMode (..),
    HelpOptions (..),
    HelpAiDocument (..),
    HelpAiArg (..),
    HelpAiOption (..),
    HelpAiSubcommand (..),
    aiHelpFooterDoc,
    runHelp,
    runNoArgs,
  )
where

import Data.Aeson qualified as J
import Data.ByteString.Lazy qualified as BL
import Data.List (dropWhileEnd, isPrefixOf)
import Data.Maybe (catMaybes, fromMaybe, isJust)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Options.Applicative
import Options.Applicative.Common
import Options.Applicative.Help.Chunk (Chunk, unChunk)
import Options.Applicative.Help.Pretty (Doc, pretty, vsep)
import Options.Applicative.Types
import System.Exit (ExitCode (..))
import System.IO (stderr, stdout)

data HelpMode
  = HelpHuman
  | HelpAi
  deriving (Eq, Show)

data HelpOptions = HelpOptions
  { hoSubcommands :: [T.Text],
    hoMode :: HelpMode
  }
  deriving (Eq, Show)

data HelpAiDocument = HelpAiDocument
  { haSchemaVersion :: T.Text,
    haCommand :: T.Text,
    haPath :: [T.Text],
    haAbout :: Maybe T.Text,
    haUsage :: T.Text,
    haArgs :: [HelpAiArg],
    haOptions :: [HelpAiOption],
    haSubcommands :: [HelpAiSubcommand],
    haExamples :: [T.Text]
  }
  deriving (Eq, Show)

instance J.ToJSON HelpAiDocument where
  toJSON d =
    J.object
      [ "schema_version" J..= haSchemaVersion d,
        "command" J..= haCommand d,
        "path" J..= haPath d,
        "about" J..= haAbout d,
        "usage" J..= haUsage d,
        "args" J..= haArgs d,
        "options" J..= haOptions d,
        "subcommands" J..= haSubcommands d,
        "examples" J..= haExamples d
      ]

data HelpAiArg = HelpAiArg
  { haaName :: T.Text,
    haaValueName :: Maybe T.Text,
    haaRequired :: Bool,
    haaMultiple :: Bool,
    haaHelp :: Maybe T.Text,
    haaPossibleValues :: [T.Text]
  }
  deriving (Eq, Show)

instance J.ToJSON HelpAiArg where
  toJSON a =
    J.object
      [ "name" J..= haaName a,
        "value_name" J..= haaValueName a,
        "required" J..= haaRequired a,
        "multiple" J..= haaMultiple a,
        "help" J..= haaHelp a,
        "possible_values" J..= haaPossibleValues a
      ]

data HelpAiOption = HelpAiOption
  { haoLong :: Maybe T.Text,
    haoShort :: Maybe T.Text,
    haoValueName :: Maybe T.Text,
    haoRequired :: Bool,
    haoTakesValue :: Bool,
    haoHelp :: Maybe T.Text,
    haoPossibleValues :: [T.Text],
    haoEnv :: Maybe T.Text
  }
  deriving (Eq, Show)

instance J.ToJSON HelpAiOption where
  toJSON o =
    J.object
      [ "long" J..= haoLong o,
        "short" J..= haoShort o,
        "value_name" J..= haoValueName o,
        "required" J..= haoRequired o,
        "takes_value" J..= haoTakesValue o,
        "help" J..= haoHelp o,
        "possible_values" J..= haoPossibleValues o,
        "env" J..= haoEnv o
      ]

data HelpAiSubcommand = HelpAiSubcommand
  { hasName :: T.Text,
    hasAbout :: Maybe T.Text
  }
  deriving (Eq, Show)

instance J.ToJSON HelpAiSubcommand where
  toJSON s =
    J.object
      [ "name" J..= hasName s,
        "about" J..= hasAbout s
      ]

data SomeParserInfo where
  SomeParserInfo :: ParserInfo a -> SomeParserInfo

data ExtractedItem
  = ExtractedArg HelpAiArg
  | ExtractedOption HelpAiOption
  | ExtractedSubcommand HelpAiSubcommand

aiHelpFooterDoc :: Doc
aiHelpFooterDoc =
  vsep
    [ pretty ("AI Help:" :: String),
      pretty ("  AI エージェント向けの JSON ヘルプは `golem help [<SUBCOMMAND>...] --ai` で取得できる。" :: String)
    ]

runNoArgs :: (String -> String) -> ParserInfo a -> IO ExitCode
runNoArgs localizeFn rootInfo = do
  renderHumanHelp localizeFn (SomeParserInfo rootInfo) []
  pure ExitSuccess

runHelp :: (String -> String) -> ParserInfo a -> [T.Text] -> Bool -> Bool -> IO ExitCode
runHelp localizeFn rootInfo subcommands humanFlag aiFlag
  | humanFlag && aiFlag = do
      TIO.hPutStrLn stderr "golem help: --human と --ai は同時に指定できません"
      pure (ExitFailure 2)
  | otherwise =
      case resolvePath [] (SomeParserInfo rootInfo) subcommands of
        Left errMsg -> do
          TIO.hPutStrLn stderr errMsg
          pure (ExitFailure 2)
        Right targetInfo ->
          case mode of
            HelpHuman -> do
              renderHumanHelp localizeFn targetInfo subcommands
              pure ExitSuccess
            HelpAi -> do
              let doc = buildAiDocument targetInfo subcommands
              BL.hPutStr stdout (J.encode doc <> "\n")
              pure ExitSuccess
  where
    mode = if aiFlag then HelpAi else HelpHuman

renderHumanHelp :: (String -> String) -> SomeParserInfo -> [T.Text] -> IO ()
renderHumanHelp localizeFn (SomeParserInfo pinfo) subcommands = do
  let progName = T.unpack (T.intercalate " " ("golem" : subcommands))
      failure = parserFailure (prefs noBacktrack) pinfo (ShowHelpText Nothing) mempty
      (msg, _) = renderFailure failure progName
  putStrLn (localizeFn msg)

resolvePath :: [T.Text] -> SomeParserInfo -> [T.Text] -> Either T.Text SomeParserInfo
resolvePath _ pinfo [] = Right pinfo
resolvePath prefix (SomeParserInfo pinfo) (name : rest) =
  case findDirectSubcommand pinfo (T.unpack name) of
    Nothing ->
      Left ("不明なサブコマンドです: " <> name <> "（経路: " <> T.intercalate " " ("golem" : prefix) <> "）")
    Just subInfo ->
      resolvePath (prefix <> [name]) subInfo rest

findDirectSubcommand :: ParserInfo a -> String -> Maybe SomeParserInfo
findDirectSubcommand pinfo target =
  case catMaybes (mapParser extractCmd (infoParser pinfo)) of
    (x : _) -> Just x
    [] -> Nothing
  where
    extractCmd :: forall x. ArgumentReachability -> Option x -> Maybe SomeParserInfo
    extractCmd _ opt = case optMain opt of
      CmdReader _ cmds -> SomeParserInfo <$> lookup target cmds
      _ -> Nothing

buildAiDocument :: SomeParserInfo -> [T.Text] -> HelpAiDocument
buildAiDocument (SomeParserInfo pinfo) subcommands =
  let usageText = extractUsage pinfo subcommands
      items = concat (mapParser (extractItems usageText) (infoParser pinfo))
      args = [a | ExtractedArg a <- items]
      opts = [o | ExtractedOption o <- items]
      subs = [s | ExtractedSubcommand s <- items]
      cmdName = if null subcommands then "golem" else last subcommands
   in HelpAiDocument
        { haSchemaVersion = "1",
          haCommand = cmdName,
          haPath = "golem" : subcommands,
          haAbout = renderChunkText (infoProgDesc pinfo),
          haUsage = usageText,
          haArgs = args,
          haOptions = opts,
          haSubcommands = subs,
          haExamples = examplesFor subcommands
        }

extractItems :: forall x. T.Text -> ArgumentReachability -> Option x -> [ExtractedItem]
extractItems usageText _ opt
  | propVisibility props == Internal = []
  | otherwise = case optMain opt of
      OptReader names _ _ ->
        let longN = firstLong names
            shortN = firstShort names
            valName = nonEmptyText (propMetaVar props)
         in [ ExtractedOption
                HelpAiOption
                  { haoLong = longN,
                    haoShort = shortN,
                    haoValueName = valName,
                    haoRequired = isOptionRequired usageText longN shortN,
                    haoTakesValue = isJust valName,
                    haoHelp = renderChunkText (propHelp props),
                    haoPossibleValues = [],
                    haoEnv = Nothing
                  }
            ]
      FlagReader names _ ->
        [ ExtractedOption
            HelpAiOption
              { haoLong = firstLong names,
                haoShort = firstShort names,
                haoValueName = Nothing,
                haoRequired = False,
                haoTakesValue = False,
                haoHelp = renderChunkText (propHelp props),
                haoPossibleValues = [],
                haoEnv = Nothing
              }
        ]
      ArgReader _ ->
        let meta = nonEmptyText (propMetaVar props)
            argName = fromMaybe "ARG" meta
         in [ ExtractedArg
                HelpAiArg
                  { haaName = argName,
                    haaValueName = meta,
                    haaRequired = isArgRequired usageText argName,
                    haaMultiple = isArgMultiple usageText argName,
                    haaHelp = renderChunkText (propHelp props),
                    haaPossibleValues = []
                  }
            ]
      CmdReader _ cmds ->
        [ ExtractedSubcommand
            HelpAiSubcommand
              { hasName = T.pack name,
                hasAbout = renderChunkText (infoProgDesc sub)
              }
        | (name, sub) <- cmds
        ]
  where
    props = optProps opt

isOptionRequired :: T.Text -> Maybe T.Text -> Maybe T.Text -> Bool
isOptionRequired usageText longN shortN =
  let tokens =
        maybe [] (\l -> ["--" <> l]) longN
          <> maybe [] (\s -> ["-" <> s]) shortN
      isOptBracketed tok = ("[" <> tok) `T.isInfixOf` usageText
      isOptPresent tok = tok `T.isInfixOf` usageText
   in any (\tok -> isOptPresent tok && not (isOptBracketed tok)) tokens

isArgRequired :: T.Text -> T.Text -> Bool
isArgRequired usageText argName =
  not (("[" <> argName) `T.isInfixOf` usageText) && (argName `T.isInfixOf` usageText)

isArgMultiple :: T.Text -> T.Text -> Bool
isArgMultiple usageText argName =
  "..." `T.isSuffixOf` argName
    || (argName <> "...") `T.isInfixOf` usageText
    || (argName <> "]...") `T.isInfixOf` usageText

firstLong :: [OptName] -> Maybe T.Text
firstLong names = case [T.pack s | OptLong s <- names] of
  (x : _) -> Just x
  [] -> Nothing

firstShort :: [OptName] -> Maybe T.Text
firstShort names = case [T.singleton c | OptShort c <- names] of
  (x : _) -> Just x
  [] -> Nothing

nonEmptyText :: String -> Maybe T.Text
nonEmptyText s =
  let t = T.strip (T.pack s)
   in if T.null t then Nothing else Just t

renderChunkText :: (Show a) => Chunk a -> Maybe T.Text
renderChunkText chunk = case unChunk chunk of
  Nothing -> Nothing
  Just doc ->
    let t = T.unwords (T.words (T.pack (show doc)))
     in if T.null t then Nothing else Just t

extractUsage :: ParserInfo a -> [T.Text] -> T.Text
extractUsage pinfo subcommands =
  let progName = T.unpack (T.intercalate " " ("golem" : subcommands))
      failure = parserFailure (prefs noBacktrack) pinfo (ShowHelpText Nothing) mempty
      (msg, _) = renderFailure failure progName
      usageLines = case dropWhile (not . ("Usage: " `isPrefixOf`)) (lines msg) of
        [] -> []
        (firstLine : rest) ->
          let firstPart = drop (length ("Usage: " :: String)) firstLine
              cont = takeWhile (" " `isPrefixOf`) rest
           in firstPart : cont
   in T.unwords (T.words (T.pack (unlines (map (dropWhileEnd (== ' ')) usageLines))))

examplesFor :: [T.Text] -> [T.Text]
examplesFor = \case
  [] ->
    [ "golem new mybook",
      "golem build",
      "golem help build --ai"
    ]
  ["new"] -> ["golem new mybook"]
  ["build"] -> ["golem build", "golem build --profile prod"]
  ["check"] -> ["golem check"]
  ["preflight"] -> ["golem preflight"]
  ["import", "markdown"] -> ["golem import markdown input.md -o chapters/01.gm"]
  ["pdf", "replace"] -> ["golem pdf replace book.pdf --page 37=fix.pdf:1 --output out.pdf"]
  ["aleph", "anchor", "encode"] -> ["golem aleph anchor encode --start 0 --end 10 main.gm"]
  ["help"] -> ["golem help", "golem help build --ai", "golem help aleph anchor encode --ai"]
  _ -> []
