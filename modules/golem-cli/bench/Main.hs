{- | golem import latex in its wasm module on what is too heavy, or too much,
for the tests of a pull request (root ADR 0883):

> golem-latex-import-limits limits
> golem-latex-import-limits compare DIRECTORY

limits converts made manuscripts, first a paper of 300,000 characters, which
has to be done within 10 seconds of the processor and 512 MB (A2), then those
that go near the limits or over them, each within 60 seconds (A3). It writes
the end and the fuel of each, which are the same on every system. compare
converts each .tex file of a directory, and main.tex of each directory in it, in
the module and in the process, which have to say the same (I5, A1, A6).
-}
module Main (main) where

import Control.Exception (evaluate)
import Control.Monad (filterM, forM, unless)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Foreign.C.Types (CLong (..))
import Golem.Cli.LatexImport
import Golem.Cli.LatexImport.Module (latexImportModule)
import Golem.Markdown.Convert (ConversionWarning, LatexFile (..), LatexImport (..), LatexTheorem, importLatex)
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..))
import Golem.Syntax.Span (FileId (..))
import System.CPUTime (getCPUTime)
import System.Directory (doesFileExist, listDirectory)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.FilePath (takeDirectory, takeExtension, takeFileName, (</>))
import System.IO (hPutStrLn, hSetEncoding, stderr, stdout, utf8)

-- | The most memory that this process has had, in MB.
foreign import ccall unsafe "golem_peak_memory" peakMemory :: IO CLong

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  getArgs >>= \case
    ["limits"] -> limits
    ["compare", directory] -> compareAll directory
    _ -> hPutStrLn stderr "usage: golem-latex-import-limits limits | compare DIRECTORY" >> exitFailure

limits :: IO ()
limits = do
  paper <- measured 10 (Just 512) ("a paper of 300,000 characters", paperOf 900)
  rest <- forM (("a paper of 1,200,000 characters", paperOf 3600) : heavy) (measured 60 Nothing)
  unless (and (paper : rest)) exitFailure

measured :: Double -> Maybe Int -> (String, Text) -> IO Bool
measured seconds memory (name, text) = do
  bytes <- evaluate (TE.encodeUtf8 text)
  before <- getCPUTime
  (r, fuel) <- importLatexUsing latexImportModule importLimits (const (pure LatexFileMissing)) [] "main.tex" (FileId 0) bytes
  end <- evaluate (maybe (T.unpack (T.unwords [c <> ": " <> diagMessage d | d@Diagnostic {diagCode = DiagnosticCode c} <- liDiagnostics r])) (\out -> "converted, " <> show (BS.length out) <> " bytes") (liSource r))
  after <- length end `seq` getCPUTime
  peak <- fromIntegral <$> peakMemory
  let cpu = fromIntegral (after - before) / 1e12 :: Double
      ok = cpu <= seconds && maybe True (peak <=) memory && null [() | Diagnostic {diagCode = DiagnosticCode "G10111"} <- liDiagnostics r]
  putStrLn (name <> ": " <> end <> "; fuel " <> show fuel <> "; " <> show (fromIntegral (round (cpu * 100) :: Int) / 100 :: Double) <> " s; peak " <> show (peak :: Int) <> " MB" <> (if ok then "" else "  FAILED: over " <> show seconds <> " s" <> maybe "" (\m -> " or " <> show m <> " MB") memory <> ", or a broken answer"))
  pure ok

compareAll :: FilePath -> IO ()
compareAll directory = do
  entries <- map (directory </>) . sort <$> listDirectory directory
  names <- filterM doesFileExist (concatMap (\e -> if takeExtension e == ".tex" then [e] else [e </> "main.tex"]) entries)
  results <- forM names $ \path -> do
    bytes <- BS.readFile path
    let reader = readBeside (const Nothing) (takeDirectory path)
        name = T.pack (takeFileName path)
    native <- importLatex reader [] name (FileId 0) bytes
    inModule <- importLatexWith importLimits reader [] name (FileId 0) bytes
    -- the module has a limit of its fuel and of its memory, which the process has not
    let stopped = [() | Diagnostic {diagCode = DiagnosticCode "G10110"} <- liDiagnostics inModule]
        same = not (null stopped) || seen native == seen inModule
    unless (null stopped) (putStrLn (path <> ": over the limits of the module"))
    unless same (putStrLn (path <> ": the module says something else\n" <> unlines (map show (liDiagnostics inModule))))
    pure same
  putStrLn (show (length (filter id results)) <> " of " <> show (length results) <> " the same")
  unless (and results && not (null results)) exitFailure
  where
    seen r = (liSource r, liWarnings r, liDiagnostics r, liFiles r, liTheorems r) :: (Maybe ByteString, [ConversionWarning], [Diagnostic], [(Text, ByteString)], [LatexTheorem])

-- | A paper of n paragraphs of 350 characters, with sections, macros, formulas, notes and citations.
paperOf :: Int -> Text
paperOf n = "\\documentclass{article}\n\\newcommand{\\kw}[1]{\\textbf{#1}}\n\\begin{document}\n" <> T.concat (map part [0 .. n - 1]) <> "\\end{document}\n"
  where
    part i = (if i `mod` 30 == 0 then "\\section{節" <> number i <> "}\\label{sec:" <> number i <> "}\n" else "") <> sentences <> "\\kw{語}と\\kw{句}は$x_" <> number i <> "$である\\footnote{注" <> number i <> "。}\\cite{a" <> number i <> "}\n\n"
    sentences = T.replicate 10 "吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。"
    number = T.pack . show

-- | The manuscripts of the table of root ADR 0883.
heavy :: [(String, Text)]
heavy =
  [ (name <> ", " <> show times <> " calls", copied body times)
  | (name, body) <-
      [ ("9 KB of \\q", T.replicate 4500 "\\q"),
        ("9 KB of \\%", T.replicate 4500 "\\%"),
        ("9 KB of \\emph{a}", T.replicate 1125 "\\emph{a}"),
        ("9 KB of $x$", T.replicate 3000 "$x$"),
        ("notes and lists", T.replicate 160 noteAndList)
      ],
    times <- [29, 60]
  ]
    <> [ ("1 MiB of \\q", "\\begin{document}\n" <> T.replicate (512 * 1024) "\\q" <> "\n\\end{document}\n"),
         ("a tower of 14 definitions", tower 14)
       ]
  where
    noteAndList = "\\footnote{甲}\\begin{itemize}\\item 乙\\end{itemize}"
    copied body times = "\\documentclass{article}\n\\newcommand{\\bb}{" <> body <> "}\n\\begin{document}\n" <> T.replicate times "\\bb " <> "\n\\end{document}\n"

    -- each definition calls the next one twice
    tower depth =
      let name i = "\\z" <> T.replicate 2 (T.singleton (toEnum (fromEnum 'a' + i)))
       in "\\documentclass{article}\n\\newcommand{"
            <> name depth
            <> "}{"
            <> T.replicate 6 noteAndList
            <> "}\n"
            <> T.concat ["\\newcommand{" <> name i <> "}{" <> name (i + 1) <> name (i + 1) <> "}\n" | i <- reverse [0 .. depth - 1 :: Int]]
            <> "\\begin{document}\n"
            <> name 0
            <> "\n\\end{document}\n"
