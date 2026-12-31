{-# LANGUAGE MultiWayIf #-}

{- | The settings of theorems that golem import latex adds to style.toml
(root ADR 0855): golem run as a process in a book, for a file and for an
editor, and the plan of what to add on made settings.
-}
module TheoremImportSpec (theoremImportTests) where

import Control.Monad (forM, forM_, when)
import Data.Aeson (Value (..), eitherDecodeStrict', encode, object, (.=))
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Either (fromRight)
import Data.List (isInfixOf, sort)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Cli.TheoremStyle (planIn, saveStyle)
import Golem.Project.Style.Theorems (AddedTheorem (..), DeclaredTheorem (..), TheoremPlan (..), planTheorems)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import System.Directory
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty hiding (after)
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)
import Toml qualified

theoremImportTests :: TestTree
theoremImportTests =
  testGroup
    "import latex: the settings of theorems (root ADR 0855)"
    [ testCase "root ADR 0855 I1, I10: a manuscript without a declaration, or that does not use it, changes no setting" $
        forM_ ["\\section{章}\n本文。\n", "\\newtheorem{thm}{定理}\n\\section{章}\n本文。\n"] $ \tex ->
          inBook (Just "# 注釈\n") tex $ \dir -> do
            (code, out, err) <- toFile dir
            assertEqual err (ExitSuccess, "") (code, out)
            styleOf dir >>= (@?= Just "# 注釈\n")
            told err @?= []
            assertBool err (not ("[paragraph-styles" `isInfixOf` err)),
      testGroup
        "root ADR 0855 I1, I2, I3, I10: the settings are put after the text that is there"
        [ testCase name $ inBook before one $ \dir -> do
            (code, out, err) <- toFile dir
            assertEqual err (ExitSuccess, "") (code, out)
            after <- fromMaybe "" <$> styleOf dir
            let old = fromMaybe "" before
            assertBool (show after) (old `T.isPrefixOf` after)
            values after @?= Map.unionWith (<>) (values old) (Map.fromList ([("paragraph-styles", Map.singleton "thm" "{}")] <> [("theorems", Map.singleton "thm" "{counter=thm,name=定理}") | withHead]))
            [name' | (name', True) <- told err] @?= ["thm"]
            assertBool err ("main.tex:1:1: warning[G10109]: 段落スタイル thm（定理）を style.toml に足しました" `isInfixOf` err)
            built dir >>= assertBool "the head" . ("定理 1.1" `T.isInfixOf`)
        | (name, before, withHead) <-
            [ ("no style.toml", Nothing, True),
              ("an empty one", Just "", True),
              ("no newline at the end", Just "[paragraph-styles.x]\nindent = \"1zw\"", True),
              ("a comment at the end", Just "[paragraph-styles.x] # 注釈\n# 終わり", True),
              ("keys with dots", Just "paragraph-styles.x.indent = \"1zw\"\n", True),
              ("the table of the styles", Just "[paragraph-styles]\nx = { indent = \"1zw\" }\n", True),
              ("a theorem without its style", Just "[theorems.thm]\nname = \"定理\"\ncounter = \"thm\"\n", False)
            ]
        ],
      testCase "root ADR 0855 I1, I10: a style without a head stays without, and a warning says so" $
        inBook (Just "[paragraph-styles.thm]\n") one $ \dir -> do
          (code, _, err) <- toFile dir
          code @?= ExitSuccess
          styleOf dir >>= (@?= Just "[paragraph-styles.thm]\n")
          told err @?= []
          assertBool err ("main.tex:1:1: warning[G10109]: 段落スタイル thm は style.toml にありますが" `isInfixOf` err),
      testCase "root ADR 0855 I1, I10: what cannot be added to stays as it is, and the settings are shown" $
        forM_ ["paragraph-styles = { x = { indent = \"1zw\" } }\n", "theorems = {}\n", "[paragraph-styles.x]\r\n", "\xFEFF", "[paragraph-styles.x\n"] $ \before ->
          inBook (Just before) one $ \dir -> do
            (code, out, err) <- toFile dir
            assertEqual err (ExitSuccess, "") (code, out)
            styleOf dir >>= (@?= Just before)
            told err @?= [("thm", False)]
            assertBool err (T.unpack settings `isInfixOf` err)
            assertBool err ("style.toml を" `isInfixOf` err || "style.toml の" `isInfixOf` err),
      testCase "root ADR 0855 I2: a word with the characters of TOML reads back as it is" $
        inBook Nothing "\\newtheorem{thm}{定\"理' [x] = \\#1\n甲}\n\\section{章}\n\\begin{thm}甲\\end{thm}\n" $ \dir -> do
          (code, _, err) <- toFile dir
          assertEqual err ExitSuccess code
          after <- fromMaybe "" <$> styleOf dir
          fmap (Map.lookup "thm") (Map.lookup "theorems" (values after)) @?= Just (Just "{counter=thm,name=定\"理' [x] = #1 甲}"),
      testCase "root ADR 0855 I1, I3, I4: a second import keeps what was changed, and puts back what was removed" $
        inBook Nothing one $ \dir -> do
          _ <- toFile dir
          added <- fromMaybe "" <$> styleOf dir
          let again before expected = do
                writeText (dir </> "style.toml") before
                removeFile (dir </> "a.gm")
                (code, _, err) <- toFile dir
                assertEqual err ExitSuccess code
                styleOf dir >>= assertEqual err (Just expected)
          again added added
          let changed = T.replace "定理" "命題" added
          again changed changed
          again "" added
          again "[paragraph-styles.thm]\n" "[paragraph-styles.thm]\n",
      testCase "root ADR 0855 I8: an output that is there is an error, and style.toml stays" $
        inBook (Just "# 注釈\n") one $ \dir -> do
          BS.writeFile (dir </> "a.gm") "existing"
          before <- tree dir
          (code, _, _) <- toFile dir
          code @?= ExitFailure 1
          tree dir >>= (@?= before),
      testCase "root ADR 0855 I8: an output in no folder is an error, and style.toml stays" $
        inBook (Just "# 注釈\n") one $ \dir -> do
          before <- tree dir
          (code, _, _) <- golemAt dir ["import", "latex", "main.tex", "--output", "no/a.gm"] ""
          code @?= ExitFailure 1
          tree dir >>= (@?= before),
      testCase "root ADR 0855 I5: an output below the book adds to its style.toml, and one out of a book to none" $
        withSystemTempDirectory "golem-theorem" $ \dir -> do
          createDirectoryIfMissing True (dir </> "book" </> "ch")
          BS.writeFile (dir </> "book" </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest))
          writeText (dir </> "main.tex") one
          (code, _, err) <- golemAt dir ["import", "latex", "main.tex", "--output", "book/ch/a.gm"] ""
          assertEqual err ExitSuccess code
          BS.readFile (dir </> "book" </> "style.toml") >>= (@?= TE.encodeUtf8 settings)
          before <- tree dir
          (code', _, err') <- golemAt dir ["import", "latex", "main.tex", "--output", "a.gm"] ""
          assertEqual err' ExitSuccess code'
          told err' @?= [("thm", False)]
          assertBool err' (T.unpack settings `isInfixOf` err')
          after <- tree dir
          Map.delete "a.gm" after @?= before,
      testCase "root ADR 0855 I5: links are not written through" $
        when (os /= "mingw32") . withSystemTempDirectory "golem-theorem" $ \dir -> do
          createDirectoryIfMissing True (dir </> "book")
          createDirectoryIfMissing True (dir </> "out")
          BS.writeFile (dir </> "book" </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest))
          writeText (dir </> "book" </> "main.tex") one
          writeText (dir </> "out" </> "shared.toml") "# 共有\n"
          createDirectoryLink (dir </> "out") (dir </> "book" </> "link")
          before <- tree dir
          (code, _, err) <- golemAt (dir </> "book") ["import", "latex", "main.tex", "--output", "link/a.gm"] ""
          assertEqual err ExitSuccess code
          told err @?= [("thm", False)]
          tree dir >>= (@?= before) . Map.delete ("out" </> "a.gm")
          createFileLink (dir </> "out" </> "shared.toml") (dir </> "book" </> "style.toml")
          (code', _, err') <- golemAt (dir </> "book") ["import", "latex", "main.tex", "--output", "b.gm"] ""
          assertEqual err' ExitSuccess code'
          told err' @?= [("thm", False)]
          assertBool err' ("シンボリックリンク" `isInfixOf` err' && T.unpack settings `isInfixOf` err')
          pathIsSymbolicLink (dir </> "book" </> "style.toml") >>= (@?= True)
          BS.readFile (dir </> "out" </> "shared.toml") >>= (@?= "# 共有\n") . TE.decodeUtf8,
      testCase "root ADR 0855 I1, I7: a style.toml that changes after it was read stays as it was made" $
        withSystemTempDirectory "golem-theorem" $ \dir ->
          forM_ [(Just "# 前\n", Just "# 後\n"), (Nothing, Just "# 後\n"), (Just "# 前\n", Nothing)] $ \(before, after) -> do
            let set = maybe (removePathForcibly (dir </> "style.toml")) (writeText (dir </> "style.toml"))
            set before
            (plan, bytes) <- planIn Nothing [theorem "thm" "定理"] dir
            fmap TE.decodeUtf8 bytes @?= before
            set after
            why <- saveStyle dir plan bytes
            assertBool "a reason" (isJust why)
            styleOf dir >>= (@?= after)
            tree dir >>= (@?= ["style.toml" | isJust after]) . Map.keys,
      testCase "root ADR 0855 I7: a style.toml that cannot be written, or whose folder cannot, stays" $
        when (os /= "mingw32") . inBook (Just "# 前\n") one $ \dir -> do
          let style = dir </> "style.toml"
          permissions <- getPermissions style
          setPermissions style (setOwnerWritable False permissions)
          (code, _, err) <- toFile dir
          assertEqual err ExitSuccess code
          told err @?= [("thm", False)]
          setPermissions style permissions
          folder <- getPermissions dir
          (plan, bytes) <- planIn Nothing [theorem "thm" "定理"] dir
          setPermissions dir (setOwnerWritable False folder)
          why <- saveStyle dir plan bytes
          setPermissions dir folder
          assertBool "a reason" (isJust why)
          styleOf dir >>= (@?= Just "# 前\n"),
      testCase "root ADR 0855 I3, I9, A1: the five forms of newtheorem in a new book are built as they are, each with one head" $
        inBook Nothing five $ \dir -> do
          (code, _, err) <- toFile dir
          assertEqual err ExitSuccess code
          text <- built dir
          forM_ ["定理 1.1", "補題 1.2", "命題 1.1", "系 1.1", "注"] $ \shown -> assertEqual (T.unpack text) 1 (T.count (shown <> "\x3000") text)
          assertBool (T.unpack text) (not ("1.3" `T.isInfixOf` text))
          length (filter ("warning[G10107]" `isInfixOf`) (lines err)) @?= 2,
      testCase "root ADR 0855 I3, I9, I10: names that are no styles, environments of many forms, and marks" $
        inBook Nothing "\\newtheorem{Thm}{甲}\n\\newtheorem{thm}{乙}\n\\newtheorem{定理}{丙}\n\\newtheorem{1a}{丁}\n\\newtheorem{code}{戊}\n\\newtheorem{a \"b'}{己}\n\\newtheorem{tex}{庚}\n\\chapter{章}\n\\begin{Thm}一。\n\n二。\\end{Thm}\n\\begin{thm}\\[x\\]である。\\end{thm}\n\\begin{thm}九。\\end{thm}\n\\begin{定理}\\label{t}\\begin{equation}\\label{e}y\\end{equation}\\end{定理}\n\\begin{1a}三\\begin{itemize}\\item 四\\end{itemize}五\\end{1a}\n\\begin{code}六\\end{code}\n\\begin{itemize}\\item \\begin{code}八\\end{code}\\end{itemize}\n\\begin{a \"b'}\\begin{itemize}\\item 七\\end{itemize}\\end{a \"b'}\n\\begin{tex}[題]八\\end{tex}\n\\ref{t}\n" $ \dir -> do
          (code, _, err) <- toFile dir
          assertEqual err ExitSuccess code
          text <- built dir
          forM_ ["甲", "乙", "丙", "丁", "戊"] $ \shown -> assertEqual (T.unpack text) 1 (T.count (shown <> " 1.1") text)
          assertEqual (T.unpack text) 1 (T.count "乙 1.2" text)
          assertEqual (T.unpack text) 0 (T.count "己 1.1" text + T.count "庚 1.1" text)
          after <- fromMaybe "" <$> styleOf dir
          sort (map fst (told err)) @?= Map.keys (Map.findWithDefault Map.empty "paragraph-styles" (values after))
          sort (map fst (told err)) @?= sort ["thm-2", "thm", "u5b9a-u7406", "t-1a", "code-2", "a-b-", "tex"],
      testCase "root ADR 0855 I9, root ADR 0835 A1: a theorem that starts with a formula of many rows has one head, and all its labels" $
        inBook Nothing "\\newtheorem{thm}{定理}[chapter]\n\\chapter{章}\n\\begin{thm}\\label{t}\\begin{align}a &= b \\label{x:1}\\\\ c &= d \\label{x:2}\\end{align}である。\\end{thm}\n\\begin{thm}\\label{u}乙。\\end{thm}\n参照\\ref{t}、\\ref{x:1}、\\ref{x:2}、\\ref{u}。\n" $ \dir -> do
          (code, _, err) <- toFile dir
          assertEqual err ExitSuccess code
          text <- built dir
          forM_ ["定理 1.1", "定理 1.2", "参照1.1、1.1、1.2、1.2。"] $ \shown -> assertEqual (T.unpack text) 1 (T.count shown text),
      testCase "root ADR 0855 A2: from the standard input to the standard output, the source alone and one line for each style" $
        withSystemTempDirectory "golem-theorem" $ \dir -> do
          (code, out, err) <- golemAt dir ["import", "latex", "-", "--output", "-"] (T.unpack one)
          assertEqual err ExitSuccess code
          out @?= "# 章\n\n@style thm\n  甲。\n"
          filter ("warning[G10109]" `isInfixOf`) (lines err) @?= ["-:1:1: warning[G10109]: 段落スタイル thm（定理）を style.toml に足してください"]
          assertBool err (T.unpack settings `isInfixOf` err),
      testCase "root ADR 0855 I11, I12: what an editor gets is what a terminal writes, and no file changes" $
        forM_ [Nothing, Just "", Just "[paragraph-styles.x]", Just "# 注釈\n", Just "[theorems.thm]\nname = \"命題\"\n"] $ \style ->
          forM_ [one, five] $ \tex -> inBook style tex $ \dir -> do
            before <- tree dir
            (code, out, err) <- editor dir [] []
            assertEqual err ExitSuccess code
            tree dir >>= (@?= before)
            told err @?= []
            length (lines out) @?= 1
            answer <- decoded out
            path ["schema"] answer @?= Just (Number 1)
            path ["style", "status"] answer @?= Just (String "append")
            (code', _, _) <- toFile dir
            code' @?= ExitSuccess
            source <- BS.readFile (dir </> "a.gm")
            path ["gm"] answer @?= Just (String (TE.decodeUtf8 source))
            after <- styleOf dir
            fmap (\t -> fromMaybe "" style <> t) (textAt ["style", "toml"] answer) @?= after,
      testCase "root ADR 0855 A3, I11: the unsaved files are read, and not the disk" $
        inBook (Just "[paragraph-styles.thm]\n[theorems.thm]\nname = \"定理\"\n") one $ \dir -> do
          before <- tree dir
          (_, out, _) <- editor dir [] []
          decoded out >>= (@?= Just (String "none")) . path ["style", "status"]
          (code, out', err) <- editor dir [] [("style.toml", "# 未保存"), ("./main.tex", "\\newtheorem{lem}{補題}\n\\section{章}\n\\input{new}\n"), ("new.tex", "\\begin{lem}乙。\\end{lem}\n")]
          assertEqual err ExitSuccess code
          answer <- decoded out'
          textAt ["gm"] answer @?= Just "# 章\n\n@style lem\n  乙。\n"
          textAt ["style", "toml"] answer @?= Just "\n\n[paragraph-styles.lem]\n\n[theorems.lem]\nname = \"補題\"\ncounter = \"lem\"\n"
          tree dir >>= (@?= before),
      testCase "root ADR 0855: the examples and the partners of the numbers in the answer" $
        inBook Nothing five $ \dir -> do
          (_, out, _) <- editor dir [] []
          answer <- decoded out
          let row environment example numbered shares = object ["environment" .= (environment :: Text), "style" .= environment, "example" .= (example :: Text), "numbered" .= (numbered :: Bool), "shares" .= (shares :: Maybe Text)]
          path ["style", "added"] answer @?= Just (Array (foldMap pure [row "thm" "定理 1.1" True Nothing, row "lem" "補題 1.1" True (Just "定理"), row "prop" "命題 1.1" True Nothing, row "cor" "系 1.1" True Nothing, row "rem" "注" False Nothing])),
      testCase "root ADR 0855: without a book, or with a style.toml that cannot be added to, an editor gets the reason and the settings" $
        inBook (Just "theorems = {}\n") one $ \dir -> do
          let isBlocked out = do
                answer <- decoded out
                path ["style", "status"] answer @?= Just (String "blocked")
                textAt ["style", "toml"] answer @?= Just settings
                assertBool out (maybe False (not . T.null) (textAt ["style", "reason"] answer))
          (_, out, _) <- editor dir [] []
          isBlocked out
          (_, out', _) <- golemAt dir ["import", "latex", "main.tex", "--snapshot-stdin", "--output", "-", "--format", "json"] (snapshot [])
          isBlocked out'
          createDirectory (dir </> "sub")
          (_, out'', _) <- golemAt dir ["import", "latex", "main.tex", "--project", "sub", "--snapshot-stdin", "--output", "-", "--format", "json"] (snapshot [])
          isBlocked out''
          -- a manifest that is not saved yet is a book
          (_, out3, _) <- golemAt dir ["import", "latex", "main.tex", "--project", "sub", "--snapshot-stdin", "--output", "-", "--format", "json"] (snapshot [("manifest.toml", "")])
          decoded out3 >>= (@?= Just (String "append")) . path ["style", "status"],
      testCase "root ADR 0855: an error of the conversion writes no answer" $
        inBook Nothing "\\newcommand{\\a}{\\a}\\a\n" $ \dir -> do
          (code, out, err) <- editor dir [] []
          assertBool err ("G10108" `isInfixOf` err)
          (code, out) @?= (ExitFailure 1, ""),
      testCase "root ADR 0855: the options that do not go together, and a path out of the folder, are errors of use" $
        inBook Nothing one $ \dir -> do
          before <- tree dir
          forM_
            [ (["main.tex", "--output", "a.gm", "--project", "."], ""),
              (["main.tex", "--output", "-", "--format", "json"], ""),
              (["main.tex", "--output", "a.gm", "--snapshot-stdin", "--format", "json"], snapshot []),
              (["main.tex", "--output", "-", "--snapshot-stdin"], snapshot []),
              (["-", "--output", "-", "--snapshot-stdin", "--format", "json"], snapshot []),
              (["main.tex", "--output", "-", "--snapshot-stdin", "--format", "json"], snapshot [("../x.tex", "")])
            ]
            $ \(args, input) -> do
              (code, out, err) <- golemAt dir (["import", "latex"] <> args) input
              assertEqual (show args <> err) (ExitFailure 2, "") (code, out)
          (code, out, _) <- golemAt dir ["import", "latex", "main.tex", "--output", "-", "--snapshot-stdin", "--format", "json"] "{"
          (code, out) @?= (ExitFailure 1, "")
          tree dir >>= (@?= before),
      testCase "root ADR 0855: the counters of environments that share numbers, and of settings that are there" $ do
        let thm = theorem "thm" "定理"
            lem = (theorem "lem" "補題") {dtGroup = "thm"}
            counters declared style = [(name, value) | (name, value) <- Map.toList (Map.findWithDefault Map.empty "theorems" (values (style <> fromRight "" (tpAppend (planTheorems declared (TE.encodeUtf8 style))))))]
        counters [thm, lem] "" @?= [("lem", "{counter=thm,name=補題}"), ("thm", "{counter=thm,name=定理}")]
        -- the group goes on with the first setting that is there
        lookup "lem" (counters [thm, lem] "[paragraph-styles.thm]\n[theorems.thm]\nname = \"定理\"\nnumber = \"{n}\"\n") @?= Just "{counter=theorem,name=補題,number={n}}"
        lookup "thm" (counters [thm, lem] "[paragraph-styles.lem]\n[theorems.lem]\nname = \"補題\"\ncounter = \"c\"\n") @?= Just "{counter=c,name=定理}"
        lookup "lem" (counters [thm, lem] "[paragraph-styles.thm]\n[theorems.thm]\nname = \"定理\"\nnumbered = false\n") @?= Just "{counter=thm,name=補題}"
        -- a name that another setting counts with is not taken
        lookup "thm" (counters [thm] "[paragraph-styles.x]\n[theorems.x]\nname = \"甲\"\ncounter = \"thm\"\n") @?= Just "{counter=thm-2,name=定理}"
        lookup "theorem" (counters [theorem "theorem" "定理"] "[paragraph-styles.x]\n[theorems.x]\nname = \"甲\"\n") @?= Just "{counter=theorem-2,name=定理}"
        lookup "theorem" (counters [theorem "theorem" "定理"] "[paragraph-styles.x]\n[theorems.x]\nname = \"甲\"\nnumbered = false\n") @?= Just "{counter=theorem,name=定理}",
      testProperty "root ADR 0855 I1, I2, I4, I10: made settings keep their bytes and their values, and are added to once" . withTests 500 . property $ do
        tables <- forAll (Gen.subsequence ["paragraph-styles.x.indent = \"1zw\"", "[page]\nsize = \"A5\"", "[fonts.'thm']", "[theorems.y]\nname = \"甲\"\ncounter = \"thm\"", "[theorems.lem]\nname = \"乙\"", "[theorems.thm]\nnumbered = false", "[paragraph-styles.thm]", "[paragraph-styles.y]\nindent = \"1zw\" # 注釈", "[theorems.z]"])
        unusual <- forAll (Gen.frequency [(3, pure []), (1, Gen.subsequence ["paragraph-styles = {}", "theorems = {}", "theorems = 1", "[[theorems]]", "x = \"\"\"", "# 注釈"])])
        let pieces = unusual <> tables
        end <- forAll (Gen.frequency [(9, Gen.element ["", "\n", "\n\n", " ", " # 終わり"]), (1, pure "\r\n")])
        declared <- forAll (Gen.subsequence [theorem "thm" "定\"\\\n\t理", (theorem "lem" "補題") {dtGroup = "thm"}, theorem "y" "乙", (theorem "rem" "注") {dtNumbered = False}, (theorem "x" "丙") {dtUsed = False}])
        let before = T.intercalate "\n" pieces <> end
            plan = planTheorems declared (TE.encodeUtf8 before)
        annotateShow plan
        cover 20 "added" (either (const False) (not . T.null) (tpAppend plan))
        case tpAppend plan of
          Left _ -> Hedgehog.assert (not (T.null (tpToml plan)))
          Right added -> do
            let after = before <> added
                styles = Map.findWithDefault Map.empty "paragraph-styles"
                new = map atStyle (tpAdded plan)
            when (added /= "") $ do
              Map.keys (styles (values after)) === sort (Map.keys (styles (values before)) <> new)
              Map.map (Map.filterWithKey (\k _ -> k `notElem` new)) (values after) === Map.unionWith (<>) (Map.map (Map.filterWithKey (\k _ -> k `notElem` new)) (values before)) (Map.fromList [(k, Map.empty) | k <- Map.keys (values after)])
            let again = planTheorems declared (TE.encodeUtf8 after)
            (tpAppend again, tpToml again, tpAdded again) === (Right "", "", [])
    ]

theorem :: Text -> Text -> DeclaredTheorem
theorem name shown = DeclaredTheorem {dtEnvironment = name, dtStyle = name, dtName = shown, dtNumbered = True, dtGroup = name, dtUsed = True}

-- | A manuscript of one theorem, and the settings of it.
one :: Text
one = "\\newtheorem{thm}{定理}\n\\section{章}\n\\begin{thm}\n甲。\n\\end{thm}\n"

settings :: Text
settings = "[paragraph-styles.thm]\n\n[theorems.thm]\nname = \"定理\"\ncounter = \"thm\"\n"

-- | A manuscript of the five forms of newtheorem.
five :: Text
five = "\\newtheorem{thm}{定理}[section]\n\\newtheorem{lem}[thm]{補題}\n\\newtheorem{prop}{命題}\n\\newtheorem{cor}{系}[subsection]\n\\newtheorem*{rem}{注}\n\\section{章}\n\\begin{thm}甲。\n\n続き。\\end{thm}\n\\begin{lem}乙。\\end{lem}\n\\begin{prop}丙。\\end{prop}\n\\begin{cor}丁。\\end{cor}\n\\begin{rem}戊。\\end{rem}\n"

-- | A new book with a style.toml, or none, and main.tex.
inBook :: Maybe Text -> Text -> (FilePath -> IO a) -> IO a
inBook style tex act = withSystemTempDirectory "golem-theorem" $ \dir -> do
  BS.writeFile (dir </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}))
  writeText (dir </> "main.tex") tex
  mapM_ (writeText (dir </> "style.toml")) style
  act dir

golemAt :: FilePath -> [String] -> String -> IO (ExitCode, String, String)
golemAt dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir}

toFile :: FilePath -> IO (ExitCode, String, String)
toFile dir = golemAt dir ["import", "latex", "main.tex", "--output", "a.gm"] ""

editor :: FilePath -> [String] -> [(Text, Text)] -> IO (ExitCode, String, String)
editor dir more files = golemAt dir (["import", "latex", "main.tex", "--project", ".", "--snapshot-stdin", "--output", "-", "--format", "json"] <> more) (snapshot files)

snapshot :: [(Text, Text)] -> String
snapshot files = T.unpack (TE.decodeUtf8 (BL.toStrict (encode (object ["revision" .= (1 :: Int), "files" .= object [Key.fromText k .= v | (k, v) <- files]]))))

-- | The text of the book as it is, in dev.
built :: FilePath -> IO Text
built dir = do
  (code, _, err) <- golemAt dir ["build", "--target", "text"] ""
  assertEqual err ExitSuccess code
  files <- tree (dir </> "build")
  -- the first of the variants of the text
  pure (TE.decodeUtf8 (BS.concat (take 1 [bytes | (name, bytes) <- Map.toList files, ".txt" `isInfixOf` name])))

styleOf :: FilePath -> IO (Maybe Text)
styleOf dir = do
  there <- doesFileExist (dir </> "style.toml")
  if there then Just . TE.decodeUtf8 <$> BS.readFile (dir </> "style.toml") else pure Nothing

writeText :: FilePath -> Text -> IO ()
writeText file = BS.writeFile file . TE.encodeUtf8

-- | The styles of the warnings, and whether they say that it was added.
told :: String -> [(Text, Bool)]
told err =
  [ (T.takeWhile (/= '（') rest, "足しました" `T.isInfixOf` rest)
  | line <- T.lines (T.pack err),
    "warning[G10109]" `T.isInfixOf` line,
    (_, found) <- [T.breakOn "段落スタイル " line],
    Just rest <- [T.stripPrefix "段落スタイル " found],
    "）を style.toml に" `T.isInfixOf` rest
  ]

-- | The bytes of the files below a folder; a link is not followed.
tree :: FilePath -> IO (Map FilePath ByteString)
tree root = go ""
  where
    go rel = do
      names <- sort <$> listDirectory (root </> rel)
      fmap Map.unions . forM names $ \name -> do
        let at = if null rel then name else rel </> name
        link <- pathIsSymbolicLink (root </> at)
        folder <- doesDirectoryExist (root </> at)
        if
          | link -> Map.singleton at . TE.encodeUtf8 . T.pack <$> getSymbolicLinkTarget (root </> at)
          | folder -> go at
          | otherwise -> Map.singleton at <$> BS.readFile (root </> at)

-- | The entries of the tables at the top of a file of settings, shown; none for a text that is no TOML.
values :: Text -> Map Text (Map Text Text)
values text = case Toml.forgetTableAnns <$> Toml.parse text of
  Right (Toml.MkTable top) -> Map.map (entries . snd) top
  Left _ -> Map.empty
  where
    entries = \case
      Toml.Table' () (Toml.MkTable t) -> Map.map (shown . snd) t
      other -> Map.singleton "" (shown other)
    shown = \case
      Toml.Table' () (Toml.MkTable t) -> "{" <> T.intercalate "," [k <> "=" <> shown v | (k, (_, v)) <- Map.toList t] <> "}"
      Toml.Text' () t -> t
      other -> T.pack (show other)

decoded :: String -> IO Value
decoded out = either (assertFailure . (<> out)) pure (eitherDecodeStrict' (TE.encodeUtf8 (T.pack out)))

path :: [Text] -> Value -> Maybe Value
path keys value = case (keys, value) of
  ([], v) -> Just v
  (k : rest, Object o) -> KeyMap.lookup (Key.fromText k) o >>= path rest
  _ -> Nothing

textAt :: [Text] -> Value -> Maybe Text
textAt keys value = case path keys value of
  Just (String t) -> Just t
  _ -> Nothing
