{- | Adjacent rubies set as one jukugo ruby (root ADR 0511 I4): k rubies
side by side, k from 2 to 4, give the PDF, HTML and plain text that one
ruby of the same bases and readings in k segments gave before root ADR
0511. The goldens were written by the commit before root ADR 0511 from
the ruby of k segments. The PDFs are compared but the instance ID of
their /ID, a hash of the source, whose notation differs.
-}
module RubyAdjacentSpec (rubyAdjacentTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf, sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver (BuildOptions (..), BuildResult (..), Target (..), build, defaultOptions)
import Golem.Syntax (isError)
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase)

-- | A ruby: the bases and readings of its parts, the reading on the other side of each, and its options.
data Word' = Word' [(Text, Text)] (Maybe [Text]) Text

-- | The rubies of k parts the test sets, in a paragraph.
wordsOf :: Int -> [Word']
wordsOf = \case
  2 ->
    [ Word' [("漢", "かん"), ("字", "じ")] Nothing "",
      Word' [("東", "とう"), ("京", "きょう")] Nothing "",
      Word' [("東", "[kenten: とう]"), ("京", "きょう")] Nothing "",
      Word' [("東", "とう"), ("京", "きょう")] (Just ["Tō", "kyō"]) "",
      Word' [("大", "おお"), ("阪", "さか")] Nothing " side=after size=0.5zw"
    ]
  3 ->
    [ Word' [("東", "とう"), ("京", "きょう"), ("都", "と")] Nothing "",
      Word' [("新", "しん"), ("幹", "かん"), ("線", "せん")] Nothing " align=1-2-1"
    ]
  _ ->
    [ Word' [("東", "とう"), ("京", "きょう"), ("都", "と"), ("庁", "ちょう")] Nothing "",
      Word' [("春", "しゅん"), ("夏", "か"), ("秋", "しゅう"), ("冬", "とう")] Nothing " overhang-side=none"
    ]

-- | A ruby written as adjacent rubies of one part each (root ADR 0511).
adjacent :: Word' -> Text
adjacent (Word' parts other options) =
  T.concat
    [ "[ruby " <> reading <> maybe "" (\os -> " other=" <> os !! i) other <> options <> ": " <> base <> "]"
    | (i, (base, reading)) <- zip [0 ..] parts
    ]

-- | The paragraph of the rubies of k parts, with text between them.
source :: Int -> Text
source k = "前" <> T.intercalate "と" (map adjacent (wordsOf k)) <> "の後。\n"

-- | The PDF, the HTML and the plain text of the book of the rubies of k parts, in the mode.
outputs :: Text -> Int -> IO (BL.ByteString, BL.ByteString, BL.ByteString)
outputs mode k = withSystemTempDirectory "golem-0511" $ \tmp -> do
  let vertical = T.replace "lines = 30" "lines = 12" . T.replace "characters = 12" "characters = 30" . T.replace "writing-mode = \"horizontal\"" "writing-mode = \"vertical\""
      style = TE.encodeUtf8 ((if mode == "vertical" then vertical else id) (TE.decodeUtf8 horizontalStyle))
  -- the PDFs were recorded before root ADR 0888, which left "both" as it was
  writeProject tmp (miniManifest <> "ruby-speech = \"both\"\n") style (source k) []
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml, TargetText], optFonts = fakeProvider}
  case (filter isError (brDiagnostics r), sort (filter (".pdf" `isSuffixOf`) (brWritten r)), sort (filter (".html" `isSuffixOf`) (brWritten r)), sort (filter (".txt" `isSuffixOf`) (brWritten r))) of
    ([], [pdf], html, txt@(_ : _)) -> do
      p <- BS.readFile pdf
      h <- mapM BS.readFile html
      t <- mapM BS.readFile txt
      pure (BL.fromStrict p, BL.fromStrict (BS.concat h), BL.fromStrict (BS.concat t))
    _ -> assertFailure (show (brDiagnostics r, brWritten r))

rubyAdjacentTests :: TestTree
rubyAdjacentTests =
  testGroup
    "adjacent rubies (root ADR 0511)"
    ( concat
        [ [ pdfCase k "horizontal",
            pdfCase k "vertical",
            goldenVsString ("root ADR 0511 I4: " <> show k <> " adjacent rubies write the HTML of one ruby of " <> show k <> " segments") (goldenAt k "html") ((\(_, h, _) -> h) <$> outputs "horizontal" k),
            goldenVsString ("root ADR 0511 I4: " <> show k <> " adjacent rubies write the plain text of one ruby of " <> show k <> " segments") (goldenAt k "txt") ((\(_, _, t) -> t) <$> outputs "horizontal" k)
          ]
        | k <- [2, 3, 4]
        ]
    )
  where
    goldenAt :: Int -> String -> FilePath
    goldenAt k ext = "test/golden/adr-0511-i4-k" <> show k <> "." <> ext
    -- the PDF but the instance ID, a hash of the source, whose notation differs
    pdfCase k mode = testCase ("root ADR 0888 I3, root ADR 0511 I4: " <> show k <> " adjacent rubies set the " <> mode <> " PDF of one ruby of " <> show k <> " segments") $ do
      (p, _, _) <- outputs (T.pack mode) k
      recorded <- BS.readFile (goldenAt k (mode <> ".pdf"))
      assertBool "the PDFs differ" (withoutInstanceId (BL.toStrict p) == withoutInstanceId recorded)

-- | A PDF with the second element of its /ID, the instance ID of the inputs, made zeros.
withoutInstanceId :: BS.ByteString -> BS.ByteString
withoutInstanceId pdf =
  let (before, rest) = BS.breakSubstring "/ID [<" pdf
      (kept, others) = BS.splitAt (BS.length "/ID [<" + 32 + BS.length "> <") rest
   in before <> kept <> BS.replicate 32 48 <> BS.drop 32 others
