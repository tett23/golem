{-# LANGUAGE GHC2021, OverloadedStrings #-}

import Control.Monad (forM_)
import qualified Data.ByteString as BS
import Data.Ratio ((%))
import qualified Data.Text as T
import qualified Data.Text.IO as T
import qualified Golem.Doc.IR as IR
import Golem.Font
import Golem.Layout.Hyphenation
import Golem.Layout.Hyphenation.EnUs (englishUS)
import Golem.Layout.Hyphenation.Fr (french)
import Golem.Layout.Hyphenation.Nl (dutch)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (Look (..))
import Golem.Syntax (FileId (..), mkSpan)
import System.Environment (getArgs)
import System.Exit (die)

americanSamples :: [(T.Text,T.Text)]
americanSamples =
  [ ("hyphenation","hyphenation")
  , ("extraordinary","extraordinary")
  , ("capital","Extraordinary")
  , ("democracy","democracy")
  , ("knowledge","knowledge")
  , ("cooperative","cooperative")
  , ("usgs-calling","calling")
  , ("usgs-nonessential","nonessential")
  , ("usgs-anteater","anteater")
  , ("usgs-tax-supported","tax-supported")
  , ("soft","extra\xADordinary")
  , ("soft-first","e\xADxtraordinary")
  , ("soft-leading","\xAD\&extraordinary")
  , ("soft-multiple","in\xAD\&com\xADpre\xADhen\xADsi\xAD\&bil\xADity")
  , ("nonbreaking","extra\x2011ordinary")
  , ("nonbreaking-usgs","tax\x2011supported")
  , ("accent-nfc","coop\xE9rative")
  , ("accent-nfd","coope\x301rative")
  , ("exception-associate","associate")
  , ("exception-present","present")
  , ("exception-project","project")
  , ("exception-reformation","reformation")
  , ("exception-table","table")
  , ("paragraph","The extraordinary calling was nonessential to a democratic society.")
  ]

dutchSamples :: [(T.Text,T.Text)]
dutchSamples =
  [ ("koosjer","koosjer")
  , ("creeren","creëren")
  , ("cafeetje","cafeetje")
  , ("ministeriele","ministeriële")
  , ("pianootje","pianootje")
  , ("creeren-manual","cre\xAD\&ëren")
  ]

main :: IO ()
main = do
  args <- getArgs
  case args of
    ["en-US", oldPath, newPath, exceptionsPath, fontPath] ->
      compareTables "en-US" 3 englishUS americanSamples oldPath newPath exceptionsPath fontPath
    ["nl", oldPath, newPath, exceptionsPath, fontPath] ->
      compareTables "nl" 2 dutch dutchSamples oldPath newPath exceptionsPath fontPath
    ["fr", fontPath] ->
      run "fr" fontPath [("fr", french)] (filter (T.isPrefixOf "accent-" . fst) americanSamples)
    _ -> die "usage: check-line-break LANGUAGE OLD NEW EXCEPTIONS FONT | fr FONT"

compareTables :: T.Text -> Int -> Patterns -> [(T.Text, T.Text)] -> FilePath -> FilePath -> FilePath -> FilePath -> IO ()
compareTables language right current inputs oldPath newPath exceptionsPath fontPath = do
  old <- parsePatterns 2 right <$> T.readFile oldPath
  new <- parsePatterns 2 right <$> T.readFile newPath
  exceptions <- T.readFile exceptionsPath
  let profiles =
        [ ("current", current)
        , ("old-bare", old)
        , ("native", new)
        , ("native+exceptions", withExceptions exceptions new)
        , ("current-file", withExceptions exceptions old)
        ]
  run language fontPath profiles inputs

run :: T.Text -> FilePath -> [(T.Text, Patterns)] -> [(T.Text, T.Text)] -> IO ()
run language fontPath profiles inputs = do
  Right font <- loadFont =<< BS.readFile fontPath
  let metrics text =
        toInteger (sum [x | (_, _, (x, _, _, _)) <- shapeUnits font (ShapeRequest text "Latn" language Horizontal [])])
          % toInteger (fontUnitsPerEm font)
      defaults = defaultComposeEnv (pt 10)
      base = defaults {ceAdvance = \_ c -> metrics (T.singleton c), ceWordAdvance = const metrics}
      env patterns = base {cePatterns = const (Just patterns), ceLook = (ceLook base) {lkLang = Just language}}
      params = defaultParams {pPretolerance = -1, pEndStretch = filStretch}
  T.putStrLn "sample\tprofile\twidth_pt\tpass\tlines\toverflows_sp\tselected"
  forM_ inputs $ \(label, sample) -> forM_ profiles $ \(profile, patterns) -> do
    let (items, _) = composeInlines (env patterns) [IR.Text (mkSpan (FileId 0) 0 0) sample]
    forM_ [15..75] $ \width -> do
      let br = breakParagraph params (const (pt width)) items
          chosen = map (items !!) (brPositions br)
          linesText = zipWith putLine (brLines br) chosen
          overflow = map (unSp . lineOverflow) (brLines br)
          selected = map breakKind chosen
      T.putStrLn $ T.intercalate "\t"
        [label, profile, tshow width, tshow (brPass br), T.intercalate "|" linesText, tshow overflow, T.intercalate "," selected]

pt :: Integer -> Sp
pt n = Sp (n * 65536)

tshow :: Show a => a -> T.Text
tshow = T.pack . show

putLine :: Line -> Item -> T.Text
putLine line chosen = T.stripEnd (mconcat (map piece (lineItems line))) <> suffix chosen
  where
    piece (Box _ c) = bcText c
    piece Glue {} = " "
    piece Penalty {} = ""
    suffix (Penalty _ _ (PatternHyphen _)) = "-"
    suffix (Penalty _ _ (SoftHyphen _)) = "-"
    suffix _ = ""

breakKind :: Item -> T.Text
breakKind (Penalty _ _ h) = tshow h
breakKind Glue {} = "glue"
breakKind Box {} = "box"

