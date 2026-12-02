{- | A document read back from its bytes, for the tests (root ADR 0495).

The product reads a document from the CBOR term a plugin returns, with
'termDocumentE' (golem-plugin); these tests start from the bytes, so this
helper reads the term first, as the product does, and rejects bytes
after it.
-}
module CborDecode (decodeDocument) where

import Codec.CBOR.Read (deserialiseFromBytes)
import Codec.CBOR.Term (decodeTerm)
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as BL
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.Cbor (describeDecodeError, termDocumentE)
import Golem.Doc.IR (Document)

decodeDocument :: ByteString -> Either Text Document
decodeDocument bs = case deserialiseFromBytes decodeTerm (BL.fromStrict bs) of
  Left e -> Left (T.pack (show e))
  Right (rest, t)
    | BL.null rest -> first describeDecodeError (termDocumentE t)
    | otherwise -> Left "CBOR の後に余分なバイト列があります"
