{- | @--force-print CODE@ of golem build and golem preflight (root ADR 0798):
the option, the options it is refused with and the summary of a build.
-}
module Golem.Cli.ForcePrint
  ( forcePrintOpt,
    forceBuildRefusal,
    forcePreflightRefusal,
    forcedSummary,
  )
where

import Data.List (find, isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Driver
import Golem.Syntax
import Options.Applicative
import System.FilePath (normalise)

-- | The codes named, each once; the text of the help differs between the two commands.
forcePrintOpt :: String -> Parser (Set ForceCode)
forcePrintOpt description =
  Set.fromList <$> many (option (eitherReader code) (long "force-print" <> metavar "CODE" <> help description))
  where
    code s = maybe (Left ("--force-print で通せないコードです: " <> s <> "（" <> T.unpack codeList <> " のいずれか）")) Right (forcedCode (T.pack s))

codeList :: Text
codeList = T.intercalate "、" (map forceCodeText forceCodes)

{- | Why --force-print is refused in a build: the targets, then each option
that it does not go with, and whether that was given.
-}
forceBuildRefusal :: Set ForceCode -> [Target] -> [(Text, Bool)] -> Maybe Text
forceBuildRefusal codes targets others
  | Set.null codes = Nothing
  | Just (name, _) <- find snd others = Just ("--force-print は " <> name <> " と使えません")
  | null targets || any (/= TargetPdf) targets = Just "--force-print は --target pdf だけと使います"
  | otherwise = Nothing

-- | Why --force-print is refused in a preflight: it writes no named PDF.
forcePreflightRefusal :: Set ForceCode -> Maybe a -> Maybe Text
forcePreflightRefusal codes target
  | not (Set.null codes), isJust target = Just "--force-print は名前付き PDF の --target と使えません"
  | otherwise = Nothing

{- | The last lines of a build with --force-print in the human format: what
was passed and how to check the PDF, or why there is none. Not a notice, so
--no-notices keeps it.
-}
forcedSummary :: BuildResult -> Text
forcedSummary r = T.unlines $ case find (".pdf" `isSuffixOf`) (brWritten r) of
  Just path ->
    let pdf = T.pack (normalise path)
     in [ "強制出力: " <> counted (filter isForced (brDiagnostics r)) "のエラーを通しました",
          "  " <> pdf,
          "入稿の前に、全ページを分版できることを確かめてください:",
          "  shem separate --dpi 600 " <> pdf <> " plates-check"
        ]
  Nothing -> ["強制出力: PDF を書いていません。" <> counted (filter isError (brDiagnostics r)) "の通せないエラーがあります"]
  where
    counted ds what =
      let codes = Map.toAscList (Map.fromListWith (+) [(c, 1 :: Int) | d <- ds, let DiagnosticCode c = diagCode d])
       in tshow (length ds)
            <> " 件"
            <> what
            <> (if null codes then "" else "（" <> T.intercalate "、" [c <> " が " <> tshow n <> " 件" | (c, n) <- codes] <> "）")
    tshow = T.pack . show
