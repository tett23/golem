module Main (main) where

import ConflictSpec qualified
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.Bytes (hex)
import Golem.TestSupport.Gen (genText)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import LanguageTagSpec qualified
import ReadSpec qualified
import RenderSpec qualified
import ShowTreeSpec qualified
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

main :: IO ()
main = enterPackageDirectory >> defaultMain tests

-- Byte offsets that fall on a code point boundary.
boundaries :: Text -> [Int]
boundaries t = scanl (+) 0 [BS.length (TE.encodeUtf8 (T.singleton c)) | c <- T.unpack t]

{- | The boundaries that are positions in a line: not between the CR and
the LF of a CRLF, which ends the line before its CR (root ADR 0685).
-}
positions :: Text -> [Int]
positions t = filter (`notElem` insideCrlf) (boundaries t)
  where
    bs = TE.encodeUtf8 t
    insideCrlf = [i | i <- BS.elemIndices 10 bs, i > 0, BS.index bs (i - 1) == 13]

-- | A list-based line index measuring columns with the given function.
naiveLineCol :: (BS.ByteString -> Int) -> Text -> Int -> LineCol
naiveLineCol measure t off =
  let bs = TE.encodeUtf8 t
      starts = 0 : map (+ 1) (BS.elemIndices 10 bs)
      l = length (takeWhile (<= off) starts) - 1
      s = starts !! l
   in LineCol l (measure (BS.take (off - s) (BS.drop s bs)))

utf16Length :: BS.ByteString -> Int
utf16Length = sum . map (\c -> if fromEnum c > 0xFFFF then 2 else 1) . T.unpack . TE.decodeUtf8

-- Bytes that count up from 0 to 250 and start again.
counting :: BS.ByteString
counting = BS.pack [fromIntegral (i `mod` 251) | i <- [0 .. 400 :: Int]]

tests :: TestTree
tests =
  testGroup
    "golem-syntax"
    [ testGroup
        "sha256"
        [ testCase "the empty string" $
            hex (sha256 "") @?= "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
          testCase "abc" $
            hex (sha256 "abc") @?= "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
          testCase "root ADR 0821 I1: two blocks of 56 bytes (FIPS 180-2)" $
            hex (sha256 "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
              @?= "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
          testCase "root ADR 0821 I1: two blocks of 112 bytes (FIPS 180-2)" $
            hex (sha256 "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu")
              @?= "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1",
          testGroup
            "root ADR 0821 I1: the padding at the ends of a block (the digests of shasum)"
            [ testCase (show n <> " times a") $ hex (sha256 (BS.replicate n 0x61)) @?= digest
            | (n, digest) <-
                [ (1, "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"),
                  (55, "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318"),
                  (56, "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a"),
                  (57, "f13b2d724659eb3bf47f2dd6af1accc87b81f09f59f2b75e5c0bed6589dfe8c6"),
                  (63, "7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34"),
                  (64, "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb"),
                  (65, "635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0"),
                  (119, "31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb"),
                  (120, "2f3d335432c70b580af0e8e1b3674a7c020d683aa5f73aaaedfdc55af904c21c"),
                  (127, "c57e9278af78fa3cab38667bef4ce29d783787a2f731d4e12200270f0c32320a"),
                  (128, "6836cf13bac400e9105071cd6af47084dfacad4e5e302c94bfed24e013afb73e"),
                  (129, "c12cb024a2e5551cca0e08fce8f1c5e314555cc3fef6329ee994a3db752166ae")
                ]
            ],
          -- the digest of the digests of the messages of 0 to 300 bytes,
          -- whose bytes count up, so that no two words of a block are equal
          testCase "root ADR 0821 I1: every length to 300 bytes" $
            hex (sha256 (BS.concat [sha256 (BS.take n counting) | n <- [0 .. 300]]))
              @?= "b90e35153500e9a471591550ee25a954527c6b4448afff95f7949a2ca93300ce",
          testCase "root ADR 0821 I1: a slice of a larger buffer is hashed as its copy" $
            [sha256 (BS.take n (BS.drop o counting)) | o <- [1 .. 9], n <- [0, 55, 56, 64, 130]]
              @?= [sha256 (BS.copy (BS.take n (BS.drop o counting))) | o <- [1 .. 9], n <- [0, 55, 56, 64, 130]],
          testCase "a million times a" $
            hex (sha256 (BS.replicate 1000000 0x61)) @?= "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0",
          -- the test suite runs with a heap limit of 64 MB (golem-syntax.cabal):
          -- the state of the rounds must not build up across the blocks
          testCase "16 MB in a bounded heap" $
            hex (sha256 (BS.replicate (16 * 1024 * 1024) 0)) @?= "080acf35a507ac9849cfcba47dc2ad83e01b75663a516279c8b9d243b719643e"
        ],
      testProperty "offset -> line/col -> offset" $ property $ do
        t <- forAll genText
        off <- forAll (Gen.element (positions t))
        let li = mkLineIndex t
        lineColToOffset li (offsetToLineCol li off) === Just off,
      testProperty "offset -> utf16 line/col -> offset" $ property $ do
        t <- forAll genText
        off <- forAll (Gen.element (positions t))
        let li = mkLineIndex t
        utf16LineColToOffset li (offsetToUtf16LineCol li off) === Just off,
      testProperty "offset -> utf8 line/col -> offset (golem-lsp ADR 0002)" $ property $ do
        t <- forAll genText
        off <- forAll (Gen.element (positions t))
        let li = mkLineIndex t
        utf8LineColToOffset li (offsetToUtf8LineCol li off) === Just off,
      testProperty "the line index agrees with a naive list-based index (golem-lsp ADR 0002)" $ property $ do
        t <- forAll genText
        off <- forAll (Gen.element (boundaries t))
        let li = mkLineIndex t
        offsetToLineCol li off === naiveLineCol (T.length . TE.decodeUtf8) t off
        offsetToUtf16LineCol li off === naiveLineCol utf16Length t off
        offsetToUtf8LineCol li off === naiveLineCol BS.length t off,
      testCase "utf8 columns inside a character, at the line end and beyond (golem-lsp ADR 0002)" $ do
        let li = mkLineIndex "漢字\nab"
        utf8LineColToOffset li (LineCol 0 1) @?= Nothing
        utf8LineColToOffset li (LineCol 0 2) @?= Nothing
        utf8LineColToOffset li (LineCol 0 3) @?= Just 3
        utf8LineColToOffset li (LineCol 0 6) @?= Just 6
        utf8LineColToOffset li (LineCol 0 7) @?= Nothing
        utf8LineColToOffset li (LineCol 1 2) @?= Just 9
        utf8LineColToOffset li (LineCol 2 0) @?= Nothing,
      testCase "lineEndOffset is the offset before the newline (golem-lsp ADR 0003)" $ do
        let li = mkLineIndex "漢字\nab"
        lineEndOffset li 0 @?= Just 6
        lineEndOffset li 1 @?= Just 9
        lineEndOffset li 2 @?= Nothing
        lineEndOffset (mkLineIndex "a\n") 1 @?= Just 2,
      testCase "root_adr0685_i2_line_end: CRLF ends a line before its CR, and the next line starts at column 0" $ do
        let li = mkLineIndex "絵😀\r\n二行目\r\n"
        lineEndOffset li 0 @?= Just 7
        lineText li 0 @?= "絵😀"
        lineText li 1 @?= "二行目"
        offsetToUtf16LineCol li 9 @?= LineCol 1 0
        utf16LineColToOffset li (LineCol 0 3) @?= Just 7
        utf16LineColToOffset li (LineCol 0 4) @?= Nothing
        utf8LineColToOffset li (LineCol 0 8) @?= Nothing
        -- a lone CR is not a newline: it stays in the line
        lineText (mkLineIndex "a\rb\n") 0 @?= "a\rb",
      -- The time-out only detects a hang, 30 seconds as every other
      -- (docs/adr/0073). The test takes about 0.06 s (2026-10), while a
      -- search linear in the line count would make the 100001 round trips
      -- take billions of steps; that regression is found by the limit of
      -- this suite in scripts/ci/suite-limits.tsv, 10 seconds by its
      -- formula (docs/adr ADR 0292, which replaced the 2 seconds of
      -- golem-lsp ADR 0002).
      localOption (mkTimeout 30000000) $
        testCase "positions on 100000 lines round-trip quickly (golem-lsp ADR 0002)" $ do
          let n = 100000 :: Int
              t = T.replicate n "漢😀a\n" <> "漢😀a"
              li = mkLineIndex t
              starts = [k * 9 | k <- [0 .. n]]
              lastOff = n * 9 + 8
          lineCount li @?= n + 1
          lineColToOffset li (offsetToLineCol li lastOff) @?= Just lastOff
          utf16LineColToOffset li (offsetToUtf16LineCol li lastOff) @?= Just lastOff
          utf8LineColToOffset li (offsetToUtf8LineCol li lastOff) @?= Just lastOff
          offsetToUtf16LineCol li lastOff @?= LineCol n 4
          all (\o -> utf8LineColToOffset li (offsetToUtf8LineCol li o) == Just o) starts @?= True
          all (\o -> utf16LineColToOffset li (offsetToUtf16LineCol li o) == Just o) starts @?= True,
      testCase "columns count code points, utf16 counts surrogate pairs" $ do
        let t = "😀a\n漢b"
            li = mkLineIndex t
        offsetToLineCol li 5 @?= LineCol 0 2
        offsetToUtf16LineCol li 5 @?= LineCol 0 3
        offsetToLineCol li 9 @?= LineCol 1 1
        lineText li 1 @?= "漢b",
      testCase "a column inside a multi-byte character has no offset" $ do
        let li = mkLineIndex "漢字"
        lineColToOffset li (LineCol 0 1) @?= Just 3
        isJust (lineColToOffset li (LineCol 0 5)) @?= False,
      testCase "profile adjusts only profile-dependent codes" $ do
        let sp = mkSpan (FileId 0) 0 1
            lbl = diagnostic "G05004" Warning sp "unused label"
            other = diagnostic "G01001" Warning sp "other"
        diagSeverity (adjustForProfile Prod lbl) @?= Error
        diagSeverity (adjustForProfile Dev lbl) @?= Warning
        diagSeverity (adjustForProfile Prod other) @?= Warning,
      testCase "G08100, a character the font has not, is a warning in dev and an error in prod (docs/adr 0081)" $ do
        let d = diagnostic "G08100" Warning (mkSpan (FileId 0) 0 1) "m"
        diagSeverity (adjustForProfile Dev d) @?= Warning
        diagSeverity (adjustForProfile Prod d) @?= Error,
      testCase "root ADR 0853: G01105, a conflict in code, is a warning in dev and an error in prod; G01104 does not change" $ do
        let code = diagnostic "G01105" Warning (mkSpan (FileId 0) 0 1) "m"
        diagSeverity (adjustForProfile Dev code) @?= Warning
        diagSeverity (adjustForProfile Prod code) @?= Error
        assertBool "G01104" (DiagnosticCode "G01104" `notElem` profileDependentCodes),
      testProperty "sorting ignores input order" $ property $ do
        ds <- forAll (Gen.list (Range.linear 0 20) genDiag)
        perm <- forAll (Gen.shuffle ds)
        sortDiagnostics ds === sortDiagnostics perm,
      testCase "file table assigns ids in registration order" $ do
        let (a, ft1) = registerFile "a.gm" emptyFileTable
            (b, ft2) = registerFile "b.gm" ft1
            (a', _) = registerFile "a.gm" ft2
        (a, b, a') @?= (FileId 0, FileId 1, FileId 0),
      testCase "json rendering is stable" $ do
        let src = "一行目\n二行目\"x\""
            files = Map.fromList [(FileId 0, SourceInfo "ch/01.gm" (mkLineIndex src))]
            d = (diagnostic "G01001" Error (mkSpan (FileId 0) 10 13) "閉じていない [") {diagFixes = [Fix "fix" [(mkSpan (FileId 0) 13 13, "]")]]}
        renderJson files [d]
          @?= "[{\"code\":\"G01001\",\"severity\":\"error\",\"span\":{\"file\":\"ch/01.gm\",\"start\":10,\"end\":13,\"line\":2,\"column\":1},\"message\":\"閉じていない [\",\"related\":[],\"fixes\":[{\"title\":\"fix\",\"edits\":[{\"span\":{\"file\":\"ch/01.gm\",\"start\":13,\"end\":13,\"line\":2,\"column\":2},\"text\":\"]\"}]}]}]\n",
      testCase "facts (golem-cli ADR 0006): none leaves the JSON as it was" $ do
        let files = Map.fromList [(FileId 0, SourceInfo "a.gm" (mkLineIndex "x"))]
            d = diagnostic "G02001" Error (mkSpan (FileId 0) 0 1) "m"
        diagFacts d @?= []
        renderJson files [d]
          @?= "[{\"code\":\"G02001\",\"severity\":\"error\",\"span\":{\"file\":\"a.gm\",\"start\":0,\"end\":1,\"line\":1,\"column\":1},\"message\":\"m\",\"related\":[],\"fixes\":[]}]\n",
      testCase "facts (golem-cli ADR 0006): written in the order given" $ do
        let files = Map.fromList [(FileId 0, SourceInfo "a.gm" (mkLineIndex "x"))]
            d = (diagnostic "G09006" Warning (mkSpan (FileId 0) 0 1) "m") {diagFacts = [("pdf-pages", FactInts [12, 13]), ("ppi", FactInt 212), ("font", FactText "f\"x"), ("names", FactTexts ["a", "b"]), ("yes", FactBool True), ("no", FactBool False)]}
        renderJson files [d]
          @?= "[{\"code\":\"G09006\",\"severity\":\"warning\",\"span\":{\"file\":\"a.gm\",\"start\":0,\"end\":1,\"line\":1,\"column\":1},\"message\":\"m\",\"related\":[],\"fixes\":[],\"facts\":{\"pdf-pages\":[12,13],\"ppi\":212,\"font\":\"f\\\"x\",\"names\":[\"a\",\"b\"],\"yes\":true,\"no\":false}}]\n"
        renderHuman files [d] @?= renderHuman files [d {diagFacts = []}],
      testCase "preflightCodes are G09002 to G09021 but the retired G09005, G09107 to G09109 (root ADR 0644), G09112, G09113, and G09114 (root ADR 0676), G09115 and G09116 (root ADR 0678), G09117 (root ADR 0837), G09118 to G09121 (root ADR 0838), and G09123 and G09124 (root ADR 0843), apart from notices and the profile" $ do
        preflightCodes @?= [DiagnosticCode (T.pack ("G090" <> (if n < 10 then "0" else "") <> show n)) | n <- [2 .. 21 :: Int], n /= 5] <> map DiagnosticCode ["G09107", "G09108", "G09109", "G09112", "G09113", "G09114", "G09115", "G09116", "G09117", "G09118", "G09119", "G09120", "G09121", "G09123", "G09124"]
        assertBool "no notice" (not (any (`elem` noticeCodes) preflightCodes))
        assertBool "no profile" (not (any (`elem` profileDependentCodes) preflightCodes)),
      testCase "every code is G or E, the two digits of its stage and three digits (docs/adr 0061, docs/adr/0160)" $ do
        let stage (DiagnosticCode c) = T.take 2 (T.drop 1 c)
            stages = \case
              "G" -> ["01", "02", "03", "04", "05", "06", "07", "08", "09"]
              "E" -> ["01", "02", "03", "04", "05", "06", "07"]
              _ -> []
            shaped (DiagnosticCode c) =
              isCodeShape c && stage (DiagnosticCode c) `elem` stages (T.take 1 c)
        [c | c <- noticeCodes <> infoCodes <> profileDependentCodes <> preflightCodes, not (shaped c)] @?= []
        -- the stage that gives each of them
        map stage noticeCodes @?= ["02", "02", "02", "02", "02", "03", "03", "03", "03", "03", "03", "04", "04", "04", "04", "05", "07", "07", "07", "07", "07", "07", "07", "07", "07", "07", "07", "07", "07", "07", "07", "07", "07", "08", "08", "08", "08", "09", "02"]
        map stage infoCodes @?= ["01", "02", "05", "07", "05"]
        map stage profileDependentCodes @?= ["05", "03", "08", "08", "07", "07", "07", "01", "02"]
        assertBool "preflight is 09" (all ((== "09") . stage) preflightCodes),
      testCase "root ADR 0810: the order of a span takes part in equality and order, and is shown when it is not 0" $ do
        let sp0 = mkSpan (FileId 2) 3 5
            sp1 = sp0 {spanNth = 1}
        spanNth sp0 @?= 0
        spanNth (plainSpan sp0) @?= 0
        assertBool "two orders are two places" (sp0 /= sp1)
        sort [sp1, mkSpan (FileId 2) 3 6, sp0, mkSpan (FileId 2) 4 5] @?= [sp0, sp1, mkSpan (FileId 2) 3 6, mkSpan (FileId 2) 4 5]
        show sp0 @?= "SrcSpan {spanFile = FileId 2, spanStart = 3, spanEnd = 5}"
        show sp1 @?= "SrcSpan {spanFile = FileId 2, spanStart = 3, spanEnd = 5, spanNth = 1}",
      testCase "root ADR 0810 I10: no range of a diagnostic that goes out has an order" $ do
        let sp n = (mkSpan (FileId 0) 3 5) {spanNth = n}
            d = (diagnostic "G04106" Warning (sp 2) "m") {diagRelated = [(sp 1, "r")], diagFixes = [Fix "f" [(sp 3, "x")]]}
            ranges x = map spanNth (diagSpan x : map fst (diagRelated x) <> [s | f <- diagFixes x, (s, _) <- fixEdits f])
        ranges d @?= [2, 1, 3]
        ranges (plainRanges d) @?= [0, 0, 0]
        plainRanges d @?= d {diagSpan = sp 0, diagRelated = [(sp 0, "r")], diagFixes = [Fix "f" [(sp 0, "x")]]}
        map ranges (finishDiagnostics Dev Nothing Set.empty True [d]) @?= [[0, 0, 0]],
      testCase "human rendering" $ do
        let src = "abc\ndef"
            files = Map.fromList [(FileId 0, SourceInfo "x.gm" (mkLineIndex src))]
        renderHuman files [diagnostic "G02001" Error (mkSpan (FileId 0) 5 6) "msg"]
          @?= "x.gm:2:2: error[G02001]: msg\n  | def\n",
      noticeTests,
      infoTests,
      orderTests,
      LanguageTagSpec.tests,
      ConflictSpec.tests,
      ReadSpec.tests,
      RenderSpec.tests,
      ShowTreeSpec.tests
    ]

-- | The notices (golem-syntax ADR 0002).
noticeTests :: TestTree
noticeTests =
  testGroup
    "notices (golem-syntax ADR 0002)"
    [ testCase "Error < Warning < Notice" $ do
        Error < Warning @?= True
        Warning < Notice @?= True,
      testCase "notices alone are no errors" $
        hasErrors [notice "G02063" sp0 "a", notice "G02062" sp0 "b"] @?= False,
      testCase "notice builds a diagnostic of severity Notice" $ do
        let d = notice "G02063" sp0 "m"
        (diagCode d, diagSeverity d, diagMessage d) @?= (DiagnosticCode "G02063", Notice, "m"),
      testCase "the profile does not change a notice" $ do
        let d = notice "G02063" sp0 "m"
        diagSeverity (adjustForProfile Prod d) @?= Notice
        diagSeverity (adjustForProfile Dev d) @?= Notice,
      testCase "no code is a notice and profile-dependent" $
        [c | c <- noticeCodes, c `elem` profileDependentCodes] @?= [],
      testCase "the codes of the shape of a code (docs/adr/0160)" $
        map isCodeShape ["G01001", "E02109", "G0101", "E021090", "e02109", "X01001", "G0100a"] @?= [True, True, False, False, False, False, False],
      testCase "the wording of the shape of a code names G and E (docs/adr/0176)" $
        map (`T.isInfixOf` codeShapeWording) ["G", "E", "5 桁の数字"] @?= [True, True, True],
      testCase "the initial notice codes" $
        noticeCodes @?= map DiagnosticCode ["G02062", "G02063", "G02064", "G02079", "G02094", "G03023", "G03100", "G03120", "G03134", "G03440", "G03441", "G04007", "G04008", "G04009", "G04011", "G05101", "G07030", "G07039", "G07045", "G07046", "G07100", "G07101", "G07112", "G07113", "G07123", "G07124", "G07126", "G07133", "G07151", "G07153", "G07168", "G07170", "G07171", "G08008", "G08139", "G08168", "G08803", "G09122", "E02109"],
      testCase "a notice early in the file comes after an error late in it" $ do
        let n = notice "G02063" (mkSpan (FileId 0) 0 1) "n"
            e = diagnostic "G02001" Error (mkSpan (FileId 1) 50 51) "e"
        sortDiagnostics [n, e] @?= [e, n],
      testCase "errors and warnings stay mixed in the order of their codes" $ do
        let w = diagnostic "G02005" Warning (mkSpan (FileId 0) 0 1) "w"
            e = diagnostic "G02001" Error (mkSpan (FileId 0) 5 6) "e"
            n = notice "G02062" (mkSpan (FileId 0) 1 2) "n"
        sortDiagnostics [e, n, w] @?= [e, w, n],
      testCase "root ADR 0800 I5: the kept PDFs are told of after the errors, the notices and the infos" $ do
        let at code severity = (diagnostic code severity (mkSpan (FileId 0) 0 1) "x") {diagSeverity = severity}
            kept = at "G08157" Warning
            others = [at "G09999" Error, at "G02063" Notice, at "G05901" Info]
        last (sortDiagnostics (kept : others)) @?= kept,
      testProperty "notices come last, whatever the input order" $ property $ do
        ds <- forAll (Gen.list (Range.linear 0 20) genDiagWithNotices)
        perm <- forAll (Gen.shuffle ds)
        let sorted = sortDiagnostics ds
        sorted === sortDiagnostics perm
        let sevs = map diagSeverity sorted
        dropWhile (== Notice) (dropWhile (/= Notice) sevs) === [],
      testCase "silencing some codes drops their notices only" $ do
        let n1 = notice "G02062" sp0 "a"
            n2 = notice "G02063" sp0 "b"
            e = diagnostic "G02062" Error sp0 "error with a silenced code"
            w = diagnostic "G02062" Warning sp0 "warning with a silenced code"
        silenceNotices (Just (Set.singleton (DiagnosticCode "G02062"))) [n1, n2, e, w] @?= [n2, e, w],
      testProperty "silencing every code drops every notice and keeps the rest" $ property $ do
        ds <- forAll (Gen.list (Range.linear 0 20) genDiagWithNotices)
        silenceNotices Nothing ds === filter ((/= Notice) . diagSeverity) ds,
      testCase "human rendering of a notice" $ do
        let src = "@listing src=a.hs\n"
            files = Map.fromList [(FileId 0, SourceInfo "chapters/01.gm" (mkLineIndex src))]
        renderHuman files [notice "G02063" (mkSpan (FileId 0) 9 17) "@listing の src= は廃止予定です。パスを最初の引数に書きます"]
          @?= "chapters/01.gm:1:10: notice[G02063]: @listing の src= は廃止予定です。パスを最初の引数に書きます\n  | @listing src=a.hs\n",
      testCase "json rendering of a notice, after the errors" $ do
        let src = "ab\ncd\n"
            files = Map.fromList [(FileId 0, SourceInfo "a.gm" (mkLineIndex src))]
            n = notice "G02063" (mkSpan (FileId 0) 0 1) "n"
            e = diagnostic "G02001" Error (mkSpan (FileId 0) 3 4) "e"
        renderJson files [n, e]
          @?= "[{\"code\":\"G02001\",\"severity\":\"error\",\"span\":{\"file\":\"a.gm\",\"start\":3,\"end\":4,\"line\":2,\"column\":1},\"message\":\"e\",\"related\":[],\"fixes\":[]},"
            <> "{\"code\":\"G02063\",\"severity\":\"notice\",\"span\":{\"file\":\"a.gm\",\"start\":0,\"end\":1,\"line\":1,\"column\":1},\"message\":\"n\",\"related\":[],\"fixes\":[]}]\n"
    ]
  where
    sp0 = mkSpan (FileId 0) 0 1

-- | The info below the notice (docs/adr 0104).
infoTests :: TestTree
infoTests =
  testGroup
    "info (docs/adr 0104)"
    [ testCase "Error < Warning < Notice < Info" $ do
        Error < Warning @?= True
        Warning < Notice @?= True
        Notice < Info @?= True,
      testCase "infos alone are no errors" $
        hasErrors [infoDiagnostic "G07047" sp0 "a", infoDiagnostic "G07047" sp0 "b"] @?= False,
      testCase "infoDiagnostic builds a diagnostic of severity Info" $ do
        let d = infoDiagnostic "G07047" sp0 "m"
        (diagCode d, diagSeverity d, diagMessage d) @?= (DiagnosticCode "G07047", Info, "m"),
      testCase "the profile does not change an info" $ do
        let d = infoDiagnostic "G07047" sp0 "m"
        diagSeverity (adjustForProfile Prod d) @?= Info
        diagSeverity (adjustForProfile Dev d) @?= Info,
      testCase "the initial info codes, apart from the notices and the profile" $ do
        infoCodes @?= [DiagnosticCode "G01031", DiagnosticCode "G02254", DiagnosticCode "G05100", DiagnosticCode "G07047", DiagnosticCode "E05108"]
        [c | c <- infoCodes, c `elem` noticeCodes] @?= []
        [c | c <- infoCodes, c `elem` profileDependentCodes] @?= [],
      testCase "an info early in the code and the file comes after a notice late in them" $ do
        let i = infoDiagnostic "G02001" (mkSpan (FileId 0) 0 1) "i"
            n = notice "G08008" (mkSpan (FileId 1) 50 51) "n"
            e = diagnostic "G09002" Error (mkSpan (FileId 1) 60 61) "e"
        sortDiagnostics [i, n, e] @?= [e, n, i],
      testProperty "errors and warnings, notices, infos, whatever the input order" $ property $ do
        ds <- forAll (Gen.list (Range.linear 0 20) genDiagWithInfos)
        perm <- forAll (Gen.shuffle ds)
        let sorted = sortDiagnostics ds
        sorted === sortDiagnostics perm
        let tier d = case diagSeverity d of
              Notice -> 1 :: Int
              Info -> 2
              _ -> 0
            tiers = map tier sorted
        Hedgehog.assert (and (zipWith (<=) tiers (drop 1 tiers))),
      testProperty "dropInfo drops every info and keeps the rest" $ property $ do
        ds <- forAll (Gen.list (Range.linear 0 20) genDiagWithInfos)
        dropInfo ds === filter ((/= Info) . diagSeverity) ds,
      testProperty "silenceInfo drops the infos of its codes only" $ property $ do
        ds <- forAll (Gen.list (Range.linear 0 20) genDiagWithInfos)
        codes <- forAll (Gen.subsequence (map DiagnosticCode ["G01001", "G02001", "G05004"]))
        let set = Set.fromList codes
        silenceInfo set ds === filter (\d -> diagSeverity d /= Info || diagCode d `notElem` codes) ds,
      testCase "silenceInfo keeps a notice of a silenced code" $ do
        let i = infoDiagnostic "G07047" sp0 "i"
            n = notice "G07047" sp0 "n"
        silenceInfo (Set.singleton (DiagnosticCode "G07047")) [i, n] @?= [n],
      testProperty "finishDiagnostics is the profile, silence-notices, silence-info and --verbose, sorted" $ property $ do
        ds <- forAll (Gen.list (Range.linear 0 20) genDiagWithInfos)
        prof <- forAll (Gen.element [Dev, Prod])
        silenced <- forAll (Gen.maybe (Set.fromList <$> Gen.subsequence (map DiagnosticCode ["G01001", "G02001", "G05004"])))
        silencedInfo <- forAll (Set.fromList <$> Gen.subsequence (map DiagnosticCode ["G01001", "G02001", "G05004"]))
        verbose <- forAll Gen.bool
        finishDiagnostics prof silenced silencedInfo verbose ds
          === sortDiagnostics ((if verbose then id else dropInfo) (silenceInfo silencedInfo (silenceNotices silenced (map (adjustForProfile prof) ds)))),
      testCase "finishDiagnostics drops an info of silence-info with --verbose" $ do
        let i = infoDiagnostic "G07047" sp0 "i"
        finishDiagnostics Dev (Just Set.empty) (Set.singleton (DiagnosticCode "G07047")) True [i] @?= []
        finishDiagnostics Dev (Just Set.empty) Set.empty True [i] @?= [i]
        finishDiagnostics Dev (Just Set.empty) Set.empty False [i] @?= [],
      testCase "silenceNotices Nothing keeps the infos" $ do
        let i = infoDiagnostic "G07047" sp0 "i"
            n = notice "G02062" sp0 "n"
        silenceNotices Nothing [i, n] @?= [i],
      testCase "human rendering of an info" $ do
        let src = "@page-break\n@blank-line\n"
            files = Map.fromList [(FileId 0, SourceInfo "chapters/02.gm" (mkLineIndex src))]
        renderHuman files [infoDiagnostic "G07047" (mkSpan (FileId 0) 12 23) "段の先頭に来た @blank-line の空きを捨てました"]
          @?= "chapters/02.gm:2:1: info[G07047]: 段の先頭に来た @blank-line の空きを捨てました\n  | @blank-line\n",
      testCase "json rendering of an info, after the notices" $ do
        let src = "ab\ncd\n"
            files = Map.fromList [(FileId 0, SourceInfo "a.gm" (mkLineIndex src))]
            i = infoDiagnostic "G02001" (mkSpan (FileId 0) 0 1) "i"
            n = notice "G02063" (mkSpan (FileId 0) 3 4) "n"
        renderJson files [i, n]
          @?= "[{\"code\":\"G02063\",\"severity\":\"notice\",\"span\":{\"file\":\"a.gm\",\"start\":3,\"end\":4,\"line\":2,\"column\":1},\"message\":\"n\",\"related\":[],\"fixes\":[]},"
            <> "{\"code\":\"G02001\",\"severity\":\"info\",\"span\":{\"file\":\"a.gm\",\"start\":0,\"end\":1,\"line\":1,\"column\":1},\"message\":\"i\",\"related\":[],\"fixes\":[]}]\n"
    ]
  where
    sp0 = mkSpan (FileId 0) 0 1

genDiagWithInfos :: Gen Diagnostic
genDiagWithInfos = do
  d <- genDiag
  sev <- Gen.element [Error, Warning, Notice, Info]
  pure d {diagSeverity = sev}

-- | The order of diagnostics: the code before the file and the position (golem-syntax ADR 0003).
orderTests :: TestTree
orderTests =
  testGroup
    "diagnostic order (golem-syntax ADR 0003)"
    [ testCase "Golem ADR 0351 I8: argument errors follow source order and same-site priority" $ do
        let at code start = diagnostic code Error (mkSpan (FileId 0) start (start + 1)) code
            unknownEarly = at "G02119" 10
            unknownLate = at "G02119" 20
            duplicateLate = at "G02077" 20
            typeLate = at "G02121" 20
        sortDiagnostics [typeLate, duplicateLate, unknownLate, unknownEarly]
          @?= [unknownEarly, unknownLate, duplicateLate, typeLate],
      testCase "Golem ADR 0351 I8: same-site missing arguments retain declaration order" $ do
        let missing = diagnostic "G02120" Error (mkSpan (FileId 0) 9 9)
            first = missing "z"
            second = missing "a"
        sortDiagnostics [first, second] @?= [first, second],
      testCase "the code comes before the position" $ do
        let a = diagnostic "G01001" Error (mkSpan (FileId 0) 40 41) "a"
            b = diagnostic "G05004" Warning (mkSpan (FileId 0) 10 11) "b"
        sortDiagnostics [b, a] @?= [a, b],
      testCase "the code comes before the file" $ do
        let a = diagnostic "G01001" Error (mkSpan (FileId 1) 0 1) "a"
            b = diagnostic "G05004" Warning (mkSpan (FileId 0) 0 1) "b"
        sortDiagnostics [b, a] @?= [a, b],
      testCase "an error comes before a notice of a smaller code, file and position" $ do
        let n = notice "G02062" (mkSpan (FileId 0) 0 1) "n"
            e = diagnostic "G05004" Error (mkSpan (FileId 1) 50 51) "e"
        sortDiagnostics [n, e] @?= [e, n],
      testCase "within a code: the file" $ do
        let a = diagnostic "G02001" Error (mkSpan (FileId 0) 9 10) "b"
            b = diagnostic "G02001" Error (mkSpan (FileId 1) 0 1) "a"
        sortDiagnostics [b, a] @?= [a, b],
      testCase "within a code and a file: the start" $ do
        let a = diagnostic "G02001" Error (mkSpan (FileId 0) 3 9) "b"
            b = diagnostic "G02001" Error (mkSpan (FileId 0) 4 5) "a"
        sortDiagnostics [b, a] @?= [a, b],
      testCase "within a code, a file and a start: the end" $ do
        let a = diagnostic "G02001" Error (mkSpan (FileId 0) 3 4) "b"
            b = diagnostic "G02001" Error (mkSpan (FileId 0) 3 5) "a"
        sortDiagnostics [b, a] @?= [a, b],
      testCase "within a code and a span: the message" $ do
        let a = diagnostic "G02001" Error (mkSpan (FileId 0) 3 4) "a"
            b = diagnostic "G02001" Error (mkSpan (FileId 0) 3 4) "b"
        sortDiagnostics [b, a] @?= [a, b],
      testProperty "neighbours never go down in (notice, code, file, start, end, message)" $ property $ do
        ds <- forAll (Gen.list (Range.linear 0 20) genDiagWithNotices)
        let key d = (diagSeverity d == Notice, diagCode d, spanFile (diagSpan d), spanStart (diagSpan d), spanEnd (diagSpan d), diagMessage d)
            keys = map key (sortDiagnostics ds)
        Hedgehog.assert (and (zipWith (<=) keys (drop 1 keys))),
      testCase "human rendering writes in the order of the codes" $ do
        let files = Map.fromList [(FileId 0, SourceInfo "x.gm" (mkLineIndex "abc\ndef"))]
            late = diagnostic "G01001" Error (mkSpan (FileId 0) 5 6) "late"
            early = diagnostic "G05004" Warning (mkSpan (FileId 0) 0 1) "early"
        renderHuman files [early, late]
          @?= "x.gm:2:2: error[G01001]: late\n  | def\nx.gm:1:1: warning[G05004]: early\n  | abc\n",
      testCase "json rendering writes in the order of the codes" $ do
        let files = Map.fromList [(FileId 0, SourceInfo "a.gm" (mkLineIndex "ab\ncd\n"))]
            late = diagnostic "G01001" Error (mkSpan (FileId 0) 3 4) "late"
            early = diagnostic "G05004" Warning (mkSpan (FileId 0) 0 1) "early"
        renderJson files [early, late]
          @?= "[{\"code\":\"G01001\",\"severity\":\"error\",\"span\":{\"file\":\"a.gm\",\"start\":3,\"end\":4,\"line\":2,\"column\":1},\"message\":\"late\",\"related\":[],\"fixes\":[]},"
            <> "{\"code\":\"G05004\",\"severity\":\"warning\",\"span\":{\"file\":\"a.gm\",\"start\":0,\"end\":1,\"line\":1,\"column\":1},\"message\":\"early\",\"related\":[],\"fixes\":[]}]\n"
    ]

genDiagWithNotices :: Gen Diagnostic
genDiagWithNotices = do
  d <- genDiag
  sev <- Gen.element [Error, Warning, Notice]
  pure d {diagSeverity = sev}

genDiag :: Gen Diagnostic
genDiag = do
  f <- Gen.int (Range.linear 0 3)
  s <- Gen.int (Range.linear 0 50)
  l <- Gen.int (Range.linear 0 5)
  code <- Gen.element ["G01001", "G02001", "G05004"]
  sev <- Gen.element [Error, Warning]
  msg <- Gen.element ["a", "b"]
  pure (diagnostic code sev (mkSpan (FileId f) s (s + l)) msg)
