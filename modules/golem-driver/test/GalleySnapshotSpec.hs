{- | The redlines of the galley (root ADR 0662): the label of the author and
the date at the offset of created_at, the snapshot of version 1 and the
tickets it stops on, and the book set again without its figures, frames
and master pages.
-}
module GalleySnapshotSpec (galleySnapshotTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver.Galley
import Golem.Syntax (FileId (..))
import Golem.Syntax.Sha256 (sha256)
import Golem.Typeset.Galley (GalleyTicket (..))
import Numeric (showHex)
import Test.Tasty
import Test.Tasty.HUnit

manuscript :: BS.ByteString
manuscript = TE.encodeUtf8 "吾輩は猫である。\n"

digest :: Text
digest = T.pack (concatMap (\w -> let s = showHex w "" in if length s == 1 then '0' : s else s) (BS.unpack (sha256 manuscript)))

manuscripts :: Map.Map Text (FileId, BS.ByteString)
manuscripts = Map.fromList [("a.gm", (FileId 3, manuscript))]

snapshotOf :: Text -> BS.ByteString
snapshotOf tickets = TE.encodeUtf8 ("{\"version\":1,\"files\":{\"a.gm\":\"" <> digest <> "\"},\"tickets\":[" <> tickets <> "]}")

ticketJson :: Text -> Int -> Int -> Text
ticketJson i s e = "{\"id\":\"" <> i <> "\",\"file\":\"a.gm\",\"start\":" <> T.pack (show s) <> ",\"end\":" <> T.pack (show e) <> ",\"author\":\"山田\",\"created_at\":\"2026-12-11T09:00:00+09:00\",\"text\":\"表記\"}"

stopsOf :: BS.ByteString -> Either [(Text, Text)] [GalleyTicket]
stopsOf bytes = either (\why -> Left [("", why)]) (snapshotTickets manuscripts) (parseSnapshot bytes)

galleySnapshotTests :: TestTree
galleySnapshotTests =
  testGroup
    "the redlines of the galley (root ADR 0662)"
    [ testCase "root_adr0662_i2_redlines: the date is that of created_at at its own offset, across the boundary of a day" $ do
        redlineLabel "山田" "2026-12-11T00:30:00+09:00" @?= Right "[山田 12/11]"
        redlineLabel "山田" "2026-12-10T23:30:00-05:00" @?= Right "[山田 12/10]"
        redlineLabel "山田" "2026-12-31T23:59:60Z" @?= Right "[山田 12/31]"
        redlineLabel "山田" "2026-01-01T00:00:00.125+14:00" @?= Right "[山田 1/1]"
        mapM_ (\t -> assertBool (T.unpack t) (either (const True) (const False) (redlineLabel "山田" t))) ["2026-12-11", "2026-02-29T00:00:00Z", "2026-12-11T09:00:00", "2026-12-11 09:00:00Z"],
      testCase "root_adr0662_i2_redlines: a snapshot of version 1 gives its tickets, an empty insertion included" $
        stopsOf (snapshotOf (ticketJson "a" 0 3 <> "," <> ticketJson "b" 9 9))
          @?= Right [GalleyTicket "a" (FileId 3) 0 3 "[山田 12/11]" "表記", GalleyTicket "b" (FileId 3) 9 9 "[山田 12/11]" "表記"],
      testCase "root_adr0662_i2_redlines: another manuscript, a duplicate ID and a range outside stop with the ID" $ do
        stopsOf (TE.encodeUtf8 ("{\"version\":1,\"files\":{\"a.gm\":\"" <> T.replicate 64 "0" <> "\"},\"tickets\":[]}")) @?= Left [("a.gm", "原稿の SHA-256 がスナップショットと一致しません")]
        either (map fst) (const []) (stopsOf (snapshotOf (ticketJson "d" 0 1 <> "," <> ticketJson "d" 1 2))) @?= ["d", "d"]
        stopsOf (snapshotOf (ticketJson "far" 0 999)) @?= Left [("far", "範囲が原稿の外にあります")]
        stopsOf (snapshotOf (ticketJson "back" 3 1)) @?= Left [("back", "範囲が原稿の外にあります")],
      testCase "root_adr0662_i2_redlines: a snapshot of another version or with other keys is not read" $ do
        either (map snd) (const []) (stopsOf "{\"version\":2,\"files\":{},\"tickets\":[]}") @?= ["未知の版です"]
        either (map snd) (const []) (stopsOf "{\"version\":1,\"files\":{},\"tickets\":[],\"x\":1}") @?= ["version、files、tickets のほかの欄があるか、欄が足りません"]
        either (map snd) (const []) (stopsOf (snapshotOf "{\"id\":\"a\"}")) @?= ["tickets の項目が id、file、start、end、author、created_at、text の組ではありません"]
    ]
