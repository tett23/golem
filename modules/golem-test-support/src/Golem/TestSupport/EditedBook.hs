{- | The small book that the tests of the state between builds edit (root ADR
0896): a model of it, its edits, and its files. An edit changes the model,
so that any may follow any.
-}
module Golem.TestSupport.EditedBook
  ( Model (..),
    Chapter (..),
    firstModel,
    edits,
    randomEdits,
    bookFiles,
    chapterNamed,
    picture,
  )
where

import Codec.Picture qualified as J
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.List (mapAccumL, unfoldr)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE

data Model = Model
  { mChapters :: ![Chapter],
    -- | the width of the figures, in zw
    mFigure :: !Int,
    -- | the gray level of the picture, whose name stays
    mPicture :: !Int,
    -- | which of the fonts given is the body, under one name
    mFont :: !Int,
    mIndent :: !Int,
    mLines :: !Int,
    mColumns :: !Int,
    mHead :: !Text,
    -- | the place of the frame at the foot of the page, in pt
    mFrame :: !Int
  }
  deriving (Show)

data Chapter = Chapter
  { cFile :: !FilePath,
    cTitle :: !Text,
    cParagraphs :: ![Text],
    -- | the paragraph that refers to pages and has a note and a term
    cNote :: !Text,
    cTerm :: !Text,
    -- | the chapter whose page is referred to
    cRefers :: !Text,
    -- | whether a wrapped figure ends the file
    cFigureLast :: !Bool
  }
  deriving (Show)

firstModel :: Model
firstModel =
  Model
    { mChapters = [chapterNamed "a" "b" False, chapterNamed "b" "c" True, chapterNamed "c" "a" False],
      mFigure = 8,
      mPicture = 100,
      mFont = 0,
      mIndent = 1,
      mLines = 12,
      mColumns = 1,
      mHead = "title",
      mFrame = 300
    }

-- | A chapter of a name, which refers to another.
chapterNamed :: Text -> Text -> Bool -> Chapter
chapterNamed name =
  Chapter (T.unpack name <> ".gm") ("Of " <> name) [words' 9, words' 30, words' 14, words' 22] ("a note of " <> name) ("term" <> name)

-- | So many words, of several lengths.
words' :: Int -> Text
words' n = T.unwords (take n (cycle ["the", "garden", "of", "a", "painter", "lies", "behind", "quiet", "walls"])) <> "."

{- | The kinds of edits, each with a number that tells one of its kind from
another: the fifteen of root ADR 0896.
-}
edits :: [(String, Int -> Model -> Model)]
edits =
  [ ("a character", \n -> inChapter n $ \c -> c {cParagraphs = atIndex n (<> "x") (cParagraphs c)}),
    ("a paragraph", \n -> inChapter n $ \c -> c {cParagraphs = let (a, b) = splitAt (n `mod` 5) (cParagraphs c) in take 9 (a <> [words' (3 + n `mod` 40)] <> b)}),
    ("a heading", \n -> inChapter n $ \c -> c {cTitle = "Of " <> words' (1 + n `mod` 12)}),
    ("a chapter", chapters),
    ("the width of the figures", \n m -> m {mFigure = 6 + n `mod` 5}),
    ("the bytes of the picture", \n m -> m {mPicture = (mPicture m + 1 + n `mod` 90) `mod` 256}),
    ("the bytes of the font", \_ m -> m {mFont = 1 - mFont m}),
    ("a value of a style", \n m -> m {mIndent = n `mod` 3}),
    ("the lines of a page", \n m -> m {mLines = 10 + n `mod` 4}),
    ("a note", \n -> inChapter n $ \c -> c {cNote = words' (1 + n `mod` 25)}),
    ("a term of the index", \n -> inChapter n $ \c -> c {cTerm = "term" <> T.pack (show (n `mod` 7))}),
    ("a reference", \n m -> inChapter n (\c -> c {cRefers = T.dropEnd 3 (T.pack (cFile (mChapters m !! ((n `div` 7) `mod` length (mChapters m)))))}) m),
    ("the running head", \n m -> m {mHead = ["title", "heading.1.short", "heading.1.numbered", "heading.1.short.last"] !! (n `mod` 4)}),
    ("the place of a frame", \n m -> m {mFrame = 290 + n `mod` 20}),
    ("the columns", \_ m -> m {mColumns = 3 - mColumns m})
  ]
  where
    -- one is added, taken away or put first
    chapters n m = case n `mod` 3 of
      0 | length now < 5 -> put (now <> [chapterNamed fresh "a" (odd n)])
      1 | length now > 2 -> put (filter ((/= cFile (now !! 1)) . cFile) now)
      _ -> put (drop 1 now <> take 1 now)
      where
        now = mChapters m
        put new = m {mChapters = map (settled new) new}
        fresh = head' [T.singleton x | x <- ['a' ..], T.unpack (T.singleton x) <> ".gm" `notElem` map cFile now]
    -- a reference to a chapter that is gone is to the first
    settled new c
      | (T.unpack (cRefers c) <> ".gm") `elem` map cFile new = c
      | otherwise = c {cRefers = T.dropEnd 3 (T.pack (cFile (head' new)))}
    head' = foldr const (error "no chapter")

inChapter :: Int -> (Chapter -> Chapter) -> Model -> Model
inChapter n f m = m {mChapters = atIndex (n `div` 5) f (mChapters m)}

-- | The element at a place, counted round and round.
atIndex :: Int -> (a -> a) -> [a] -> [a]
atIndex n f xs = [if i == n `mod` length xs then f x else x | (i, x) <- zip [0 ..] xs]

-- | So many edits from a seed, each with the model after it.
randomEdits :: Int -> Int -> Model -> [(String, Model)]
randomEdits seed count start = snd (mapAccumL step start (pairs (take (2 * count) (drop 4 (unfoldr (\s -> let t = next s in Just (t `div` 65536, t)) seed)))))
  where
    next s = (s * 1103515245 + 12345) `mod` 2147483648
    pairs (a : b : rest) = (a, b) : pairs rest
    pairs _ = []
    step m (which, n) = let (name, edit) = edits !! (which `mod` length edits); after = edit n m in (after, (name <> " " <> show n, after))

-- | The files of the book, with the two fonts.
bookFiles :: [BS.ByteString] -> Model -> Map FilePath BS.ByteString
bookFiles fonts m =
  Map.fromList $
    [ ("manifest.toml", utf8 manifest),
      ("style.toml", utf8 style),
      ("fonts/body.otf", fonts !! mFont m),
      ("images/p.png", picture (mPicture m)),
      ("index.gm", "@index\n")
    ]
      <> [(cFile c, utf8 (chapter c)) | c <- mChapters m]
  where
    utf8 = TE.encodeUtf8
    num = T.pack . show
    manifest =
      T.unlines
        [ "chapters = [" <> T.intercalate ", " ["\"" <> T.pack f <> "\"" | f <- map cFile (mChapters m) <> ["index.gm"]] <> "]",
          "[metadata]",
          "id = \"urn:uuid:11111111-2222-4333-8444-555555555555\"",
          "title = \"T\"",
          "language = \"en\"\ndate = 2026-10-11",
          "[source]",
          "paragraph-separator = \"blank-line\"",
          "[targets.pdf]"
        ]
    style =
      T.unlines
        [ "[page]\nsize = \"A6\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"",
          "[page.grid]\nfont-size = \"9pt\"\ncharacters = " <> num (if mColumns m == 2 then 11 else 24 :: Int),
          "lines = " <> num (mLines m) <> "\nline-pitch = \"15pt\"\ncolumns = " <> num (mColumns m) <> (if mColumns m == 2 then "\ncolumn-gap = \"2zw\"" else ""),
          "position = { top = \"14mm\", gutter = \"12mm\" }",
          "[fonts.body]\nja = \"fonts/body.otf\"\nlatin = \"fonts/body.otf\"",
          "[paragraph-styles.body]\nfirst-line-indent = \"" <> num (mIndent m) <> "zw\"",
          "[headings.1]\nnumber = \"{n}\"",
          "[figures]\nnumber = \"F{n}\"",
          "[frames.foot]\nx = \"40pt\"\ny = \"" <> num (mFrame m) <> "pt\"\nwidth = \"120pt\"\nheight = \"20pt\"\ntext = \"foot [folio]\"",
          "[masters.body]\nframes = [\"foot\"]\nfolio = { position = \"bottom-outside\", format = \"{n}\" }",
          "running-head = { position = \"top-outside\", content = \"" <> mHead m <> "\" }"
        ]
    chapter c =
      T.intercalate "\n\n" $
        ["@label " <> T.dropEnd 3 (T.pack (cFile c)) <> "\n# " <> cTitle c]
          <> cParagraphs c
          <> ["See page [ref-page " <> cRefers c <> "] and page [ref-page " <> T.dropEnd 3 (T.pack (cFile c)) <> "].[note: " <> cNote c <> "][index reading=" <> cTerm c <> ": the " <> cTerm c <> "]", "A character not in the font: 字."]
          <> ["@figure images/p.png alt=\"p\"" <> (if mColumns m == 2 then "" else " wrap=end") <> " width=" <> num (mFigure m) <> "zw\n  The figure of " <> cTitle c <> ".\n" | cFigureLast c]

-- | A picture of 4 by 4 pixels from a gray on.
picture :: Int -> BS.ByteString
picture gray = BL.toStrict (J.encodePng (J.generateImage (\x _ -> fromIntegral ((gray + x) `mod` 256) :: J.Pixel8) 4 4))
