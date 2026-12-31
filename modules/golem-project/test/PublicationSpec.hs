-- | The resolution of publication profiles (root ADR 0664).
module PublicationSpec (tests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.Either (isLeft)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Project.Manifest (readTomlTable)
import Golem.Project.Publication
import Test.Tasty
import Test.Tasty.HUnit
import Toml.Semantics (Table' (..), Value' (..))

table :: Text -> Table' ()
table src = maybe (error "TOML") (() <$) (readTomlTable src)

-- | The style of the project: B6 with a body paragraph style that has a rule.
projectStyle :: Table' ()
projectStyle = table "[page]\nsize = \"B6\"\n[fonts.body]\nja = \"fonts/a.otf\"\n[paragraph-styles.body]\nregex-styles = [{ pattern = \"x\", style = \"bold\" }]\n"

styles :: Map.Map FilePath (Table' ())
styles = Map.fromList [("profiles/a5.toml", table "[page]\nsize = \"A5\"\n")]

resolve :: Text -> Either [Text] Resolved
resolve src = case parsePublication src of
  Left es -> Left (map pubErrorCode es)
  Right pub -> either (Left . map pubErrorCode) Right (resolvePublication styles (Just projectStyle) pub)

at :: [Text] -> Resolved -> Maybe (Value' ())
at path r = resolvedStyle r >>= go path
  where
    go ks (MkTable m) = case ks of
      [k] -> snd <$> Map.lookup k m
      k : rest | Just (_, Table' () t) <- Map.lookup k m -> go rest t
      _ -> Nothing

origin :: Key -> Resolved -> [Text]
origin k = Map.findWithDefault [] k . resolvedOrigins

text :: Text -> Value' ()
text = Text' ()

ok :: Text -> IO Resolved
ok src = either (assertFailure . ("refused: " <>) . show) pure (resolve src)

refused :: Text -> Text -> Assertion
refused code src = case resolve src of
  Left codes -> assertBool (show codes) (code `elem` codes)
  Right r -> assertFailure ("resolved: " <> show r)

tests :: TestTree
tests =
  testGroup
    "publication profiles (root ADR 0664)"
    [ testGroup
        "root_adr0664_i1_resolve"
        [ testCase "no selection: the project as it is" $ do
            r <- ok "version = 1\n"
            resolvedStyle r @?= Nothing
            resolvedOrigins r @?= Map.empty,
          testCase "a and a.b: only the former is an ID" $ do
            assertBool "a" (validIdentifier "a")
            assertBool "a.b" (not (validIdentifier "a.b"))
            refused "G03420" "version = 1\n[selection]\nbook = \"a.b\"\n[profiles.\"a.b\"]\nkind = \"book\"\n"
            _ <- ok "version = 1\n[selection]\nbook = \"a\"\n[profiles.a]\nkind = \"book\"\n"
            pure (),
          testCase "without a series the book inherits the label" $ do
            r <- ok "version = 1\n[selection]\nlabel = \"l\"\nbook = \"b\"\n[profiles.l]\nkind = \"label\"\ntrim = { width = \"128mm\", height = \"182mm\" }\n[profiles.b]\nkind = \"book\"\npreflight = \"pf.toml\"\n"
            at ["page", "size", "width"] r @?= Just (text "128mm")
            origin KeyTrim r @?= ["label:l"]
            origin KeyPreflight r @?= ["book:b"],
          testCase "the lint of the role and of the author: the author's without a lock" $ do
            r <- ok "version = 1\n[selection]\nrole = \"proof\"\nauthor = \"tanaka\"\n[profiles.proof]\nkind = \"role\"\nlint = \"lint/proof.toml\"\n[profiles.tanaka]\nkind = \"author\"\nlint = \"lint/tanaka.toml\"\n"
            Map.lookup KeyLint (resolvedResources r) @?= Just (File "lint/tanaka.toml")
            origin KeyLint r @?= ["role:proof", "author:tanaka"],
          testCase "without a role the author inherits the book" $ do
            r <- ok "version = 1\n[selection]\nbook = \"b\"\nauthor = \"w\"\n[profiles.b]\nkind = \"book\"\nstyle = \"profiles/a5.toml\"\n[profiles.w]\nkind = \"author\"\nfonts = { body = { ja = \"fonts/w.otf\", recipe = \"ktav/w.toml\", sources = [\"src/w.otf\"] } }\n"
            at ["page", "size"] r @?= Just (text "A5")
            at ["fonts", "body", "ja"] r @?= Just (text "fonts/w.otf")
            at ["fonts", "body", "recipe"] r @?= Nothing
            resolvedFilesOf r @?= ["profiles/a5.toml", "ktav/w.toml", "src/w.otf", "fonts/w.otf"],
          testCase "an author that empties the rules undoes that paragraph style only" $ do
            r <- ok "version = 1\n[selection]\nbook = \"b\"\nauthor = \"w\"\n[profiles.b]\nkind = \"book\"\nregex = { quote = [{ pattern = \"y\", style = \"bold\" }] }\n[profiles.w]\nkind = \"author\"\nregex = { body = [] }\n"
            at ["paragraph-styles", "body", "regex-styles"] r @?= Just (List' () [])
            assertBool "quote kept" (isJust (at ["paragraph-styles", "quote", "regex-styles"] r)),
          testCase "an empty array of extensions is an explicit removal" $ do
            r <- ok "version = 1\n[selection]\nlabel = \"l\"\nbook = \"b\"\n[profiles.l]\nkind = \"label\"\nextensions = [\"filters/a.emet\"]\n[profiles.b]\nkind = \"book\"\nextensions = []\n"
            Map.lookup KeyExtensions (resolvedResources r) @?= Just (Ordered []),
          testCase "every combination of the five layers resolves in their order" $
            mapM_
              ( \chosen -> do
                  let ids = [(l, layerName l <> "x") | l <- chosen]
                      src =
                        "version = 1\n[selection]\n"
                          <> T.concat [layerName l <> " = \"" <> i <> "\"\n" | (l, i) <- ids]
                          <> T.concat ["[profiles." <> i <> "]\nkind = \"" <> layerName l <> "\"\nlint = \"" <> i <> ".toml\"\n" | (l, i) <- ids]
                  r <- ok src
                  origin KeyLint r @?= [layerName l <> ":" <> i | (l, i) <- ids]
                  Map.lookup KeyLint (resolvedResources r) @?= (File . T.unpack . (<> ".toml") . snd <$> lastMaybe ids)
              )
              (subsets [minBound .. maxBound])
        ],
      testGroup
        "root_adr0664_i2_lock"
        [ testCase "a lint the book locks, changed by the role: refused" $
            refused "G03421" "version = 1\n[selection]\nbook = \"b\"\nrole = \"r\"\n[profiles.b]\nkind = \"book\"\nlocked = [\"lint\"]\nlint = \"a.toml\"\n[profiles.r]\nkind = \"role\"\nlint = \"b.toml\"\n",
          testCase "the same value again is not a change" $ do
            _ <- ok "version = 1\n[selection]\nbook = \"b\"\nrole = \"r\"\n[profiles.b]\nkind = \"book\"\nlocked = [\"lint\"]\nlint = \"a.toml\"\n[profiles.r]\nkind = \"role\"\nlint = \"a.toml\"\n"
            pure (),
          testCase "a locked trim, changed: refused" $
            refused "G03421" "version = 1\n[selection]\nlabel = \"l\"\nbook = \"b\"\n[profiles.l]\nkind = \"label\"\nlocked = [\"trim\"]\ntrim = { width = \"128mm\", height = \"182mm\" }\n[profiles.b]\nkind = \"book\"\ntrim = { width = \"148mm\", height = \"210mm\" }\n",
          testCase "a locked trim, changed through a replaced style: refused" $
            refused "G03421" "version = 1\n[selection]\nlabel = \"l\"\nbook = \"b\"\n[profiles.l]\nkind = \"label\"\nlocked = [\"trim\"]\n[profiles.b]\nkind = \"book\"\nstyle = \"profiles/a5.toml\"\n",
          testCase "an undefined reference, a wrong kind and a duplicate ID: refused before resolving" $ do
            refused "G03420" "version = 1\n[selection]\nbook = \"nope\"\n"
            refused "G03420" "version = 1\n[selection]\nbook = \"l\"\n[profiles.l]\nkind = \"label\"\n"
            refused "G03420" "version = 1\n[selection]\nlabel = \"l\"\nbook = \"l\"\n[profiles.l]\nkind = \"label\"\n",
          testCase "a version other than 1, an unknown key and a path out of the project: refused" $ do
            assertBool "version" (isLeft (parsePublication "version = 2\n"))
            assertBool "unknown" (isLeft (parsePublication "version = 1\nnope = 1\n"))
            assertBool "outside" (isLeft (parsePublication "version = 1\n[profiles.l]\nkind = \"label\"\nlint = \"../x.toml\"\n"))
        ],
      testCase "root_adr0664_i1_resolve: the lock has no date, no absolute path, and its keys in UTF-8 order" $ do
        let src = "version = 1\n[selection]\nlabel = \"l\"\n[profiles.l]\nkind = \"label\"\nlint = \"lint.toml\"\n"
        pub <- either (assertFailure . show) pure (parsePublication src)
        r <- ok src
        let lock = renderLock pub r (LockInput (Map.fromList [("lint.toml", "x")]) (Map.fromList [("golem", "1.0.0")]) Nothing)
        lock
          @?= T.unlines
            [ "{",
              "  \"extensions\": [],",
              "  \"files\": {",
              "    \"lint.toml\": \"" <> sha256Hex "x" <> "\"",
              "  },",
              "  \"origins\": {",
              "    \"lint\": [",
              "      \"label:l\"",
              "    ]",
              "  },",
              "  \"selection\": {",
              "    \"label\": \"l\"",
              "  },",
              "  \"tools\": {",
              "    \"golem\": \"1.0.0\"",
              "  },",
              "  \"version\": 1",
              "}"
            ],
      testCase "root_adr0848_i4_lock: the lock of an edition is named after its publication file, and never publication.lock.json" $ do
        let edition = selectedEdition =<< either (const Nothing) Just (parsePublication (profile "output = \"bunko\"\n"))
        [lockFileNameOf p edition | p <- ["editions/bunko.toml", "editions/kdp.toml", "publication.toml"]]
          @?= ["bunko.edition.lock.json", "kdp.edition.lock.json", "publication.edition.lock.json"]
        lockFileNameOf "editions/bunko.toml" Nothing @?= "publication.lock.json",
      testCase "root_adr0848_i2_i3_isolation: a manifest without output, a name that is not one, and a manifest.toml under the root are refused" $ do
        resolvedManifest <$> resolve (profile "manifest = \"editions/b.toml\"\noutput = \"bunko\"\n") @?= Right (Just "editions/b.toml")
        resolvedManifest <$> resolve (profile "manifest = \"./manifest.toml\"\noutput = \"bunko\"\n") @?= Right (Just "manifest.toml")
        resolvedManifest <$> resolve (profile "output = \"bunko\"\n") @?= Right Nothing
        refused "G03420" (profile "manifest = \"editions/b.toml\"\n")
        forM_ ["con", "", "Bunko", "a/b"] $ \name -> refused "G03420" (profile ("output = \"" <> name <> "\"\n"))
        forM_ ["editions/manifest.toml", "Editions/Manifest.TOML"] $ \path -> refused "G03420" (profile ("manifest = \"" <> path <> "\"\noutput = \"bunko\"\n")),
      testCase "root_adr0848_i10_positions: a place in the style written with a key over it goes to the same key or value of its file" $ do
        let file = "# 文庫\n[page]\nsize = \"A5\" # 判型\n\n[\"見出し\"]\n\"色\" = { \"濃さ\" = 7, list = [1, 22] }\n"
        r <- either (assertFailure . show) pure (parsePublication (profile "trim = { width = \"105mm\", height = \"148mm\" }\n")) >>= either (assertFailure . show) pure . resolvePublication Map.empty (Just (table file))
        rendered <- maybe (assertFailure "no style") (pure . renderStyle) (resolvedStyle r)
        let offsetOf needle t = BS.length (TE.encodeUtf8 (fst (T.breakOn needle t)))
        forM_ ["7", "22", "\"濃さ\""] $ \needle -> styleOrigin file rendered (offsetOf needle rendered) @?= offsetOf needle file
        -- a key that the publication wrote is at the table around it
        styleOrigin file rendered (offsetOf "\"105mm\"" rendered) @?= offsetOf "size" file
    ]
  where
    profile keys = "version = 1\n[selection]\nbook = \"b\"\n[profiles.b]\nkind = \"book\"\n" <> keys
    subsets = foldr (\x acc -> acc <> map (x :) acc) [[]]
    lastMaybe xs = if null xs then Nothing else Just (last xs)
