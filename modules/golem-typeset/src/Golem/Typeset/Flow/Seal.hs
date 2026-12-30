{-# OPTIONS_GHC -Wwarn #-}
{- | PoC: a unit is composed from sealed values. Every field of the flow, of
the input and of the unit is one of three: it is in the key of the unit, it
is a paragraph or a character style whose name is written down when it is
read, or reading it marks the unit as one that is not kept. The records are
taken apart and made by position, so a field added to one of them does not
compile until it is put under one of the three.
-}
module Golem.Typeset.Flow.Seal
  ( Dep (..),
    Trace,
    Sealed (..),
    newTrace,
    readTrace,
    onlyReading,
    sealFlow,
    sealUnit,
    sealGrouped,
    roundInput,
    styleRest,
    hash128,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString.Unsafe qualified as BU
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.Map.Lazy qualified as LM
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Foreign.Ptr (castPtr)
import Foreign.Storable (pokeByteOff)
import GHC.Fingerprint (Fingerprint (..), fingerprintData)
import Data.ByteString.Internal qualified as BI
import Data.Word (Word64)
import Golem.Length (Sp)
import Golem.LayoutSpec (PageGeometry (..))
import Golem.Project (Manifest (..), Project (..))
import Golem.Project.Style.Local (LocalStyles (..))
import Golem.Project.Style.Types (Style (..))
import Golem.Syntax (SrcSpan (..))
import Golem.Typeset.Flow.Types
import Golem.Typeset.Fonts (PdfInput (..))
import System.IO.Unsafe (unsafePerformIO)

-- | A definition read: of which style (the book's or the document's), of which kind, and its name.
data Dep = Dep {depOfDocument :: !Bool, depParagraph :: !Bool, depName :: !Text}
  deriving stock (Eq, Ord, Show)

-- | What was read: the definitions, and the first value read that no key has.
data Trace
  = Trace !(IORef (Set.Set Dep, Maybe String))
  | -- | nothing but these definitions may be read: a unit composed again with it shows that its trace has all that it read
    Only !(Set.Set Dep)

newTrace :: IO Trace
newTrace = Trace <$> newIORef (Set.empty, Nothing)

readTrace :: Trace -> IO (Set.Set Dep, Maybe String)
readTrace (Trace r) = readIORef r
readTrace (Only s) = pure (s, Nothing)

onlyReading :: Set.Set Dep -> Trace
onlyReading = Only

noting :: Trace -> Dep -> a -> a
noting (Only s) d x = if Set.member d s then x else error ("PoC: read, and not written down: " <> show d)
noting (Trace r) d x = unsafePerformIO (atomicModifyIORef' r (\(s, w) -> ((Set.insert d s, w), ()))) `seq` x
{-# NOINLINE noting #-}

-- | A value no key has: the unit that reads it is not kept.
outside :: Trace -> String -> a -> a
outside (Only _) what _ = error ("PoC: read, and not written down: " <> what)
outside (Trace r) what x = unsafePerformIO (atomicModifyIORef' r (\(s, w) -> ((s, maybe (Just what) Just w), ()))) `seq` x
{-# NOINLINE outside #-}

-- | Not in a key and read by no composition of a unit: reading it stops the build.
never :: String -> a
never what = error ("PoC: " <> what <> " is read by the composition of a unit, and is in no key")

tracedStyle :: Trace -> Bool -> Style -> Style
tracedStyle t ofDocument st =
  (withoutPages st)
    { stCharStyles = LM.mapWithKey (noting t . Dep ofDocument False) (stCharStyles st),
      stParaStyles = LM.mapWithKey (noting t . Dep ofDocument True) (stParaStyles st)
    }

-- | The style without what is of the pages.
withoutPages :: Style -> Style
withoutPages st = st {stMasters = gone "masters" (stMasters st), stMasterDefs = gone "master definitions" (stMasterDefs st), stFrames = gone "frames" (stFrames st), stFrameLinks = gone "frame links" (stFrameLinks st), stPaths = gone "paths" (stPaths st)}

gone :: String -> Map k a -> Map k a
gone what = LM.map (const (never what))

{- | What every unit of a document may read of a style, but the definitions
of its paragraph and character styles: their names alone.
-}
styleRest :: Style -> ByteString
styleRest st = TE.encodeUtf8 (T.pack (show (Map.keys (stCharStyles st), Map.keys (stParaStyles st), st {stCharStyles = Map.empty, stParaStyles = Map.empty, stMasters = Map.empty, stMasterDefs = Map.empty, stFrames = Map.empty, stFrameLinks = Map.empty, stPaths = Map.empty})))

{- | What every unit may read of the flow: with 'sealFlow', which hands over
the same values, and nothing it does not hand over.
-}
roundInput :: FlowEnv -> ByteString
roundInput (FlowEnv inp geom _fonts _assumed params measure atEnd _bodyEnv _tocReserve _sourceAt reserve _document) =
  TE.encodeUtf8 (T.pack (show ((projectManifest (piProject inp)) {manifestChapters = []})))
    <> styleRest (piStyle inp)
    <> TE.encodeUtf8 (T.pack (show (geom {pgMasters = Map.empty}, params, measure, atEnd, reserve, Map.filter (/= mempty) (Map.map lsHyphenationExceptions (piLocalStyles inp)))))

{- | The flow a unit is composed in. The places of the characters are asked
only of the spans that @known@ says the key has the source of. The cuts
are those the key has; without any there, reading those of the round marks.
-}
sealFlow :: Trace -> (SrcSpan -> Bool) -> Map Int (Map Int (Sp, Sp)) -> FlowEnv -> FlowEnv
sealFlow t known knownCuts (FlowEnv inp geom fonts assumed params measure atEnd _bodyEnv tocReserve sourceAt reserve document) = fe
  where
    fe = FlowEnv sealedInput geom {pgMasters = gone "the geometry of masters" (pgMasters geom)} fonts sealedAssumed params measure atEnd body (outside t "toc reserve" tocReserve) places reserve (outside t "document" document)
    body = lookEnv fe (bodyLook (piStyle sealedInput) (pgFontSize geom))
    places sp = if known sp then sourceAt sp else outside t "a source" (sourceAt sp)
    sealedAssumed = case assumed of
      Assumed labels marks cuts masters unplaced -> Assumed (outside t "pages" labels) (outside t "pages of marks" marks) (if Map.null cuts || not (Map.null knownCuts) then knownCuts else outside t "cuts" cuts) (outside t "masters" masters) (outside t "pages" unplaced)
    sealedInput = case inp of
      PdfInput files project style book parallel inputs bibliography marks localStyles masters styleFile runningVars projectVars styleText paths scope ->
        PdfInput
          (outside t "files" files)
          (sealedProject project)
          (tracedStyle t False style)
          (outside t "book" book)
          parallel
          (outside t "inputs" inputs)
          (outside t "bibliography" bibliography)
          (outside t "marks" marks)
          (LM.map localRest localStyles)
          (outside t "masters" masters)
          (outside t "style file" styleFile)
          (outside t "running vars" runningVars)
          (outside t "project vars" projectVars)
          (outside t "style text" styleText)
          (outside t "paths" paths)
          (outside t "scope" scope)
    localRest ls = LocalStyles (gone "local styles" (lsCharStyles ls)) (gone "local styles" (lsParaStyles ls)) (gone "local styles" (lsRegexStyles ls)) (lsHyphenationExceptions ls) (gone "local styles" (lsGradients ls))

{- | The project: the manifest but for its chapters, which is in the key
of every unit; a list of the chapters stops the build when an entry of it
is read.
-}
sealedProject :: Project -> Project
sealedProject (Project _ _ _ _ manifest _ _ _ _ _ _) =
  Project (never "root") (never "files of the project") (never "manifest file") (never "manifest text") manifest {manifestChapters = [never "chapters"]} (never "chapters") (never "sources") (never "imports") (never "order") (never "source settings") (never "syntax")

-- | A unit as it is composed, and the widths of the markers of its lists.
data Sealed = Sealed {slUnit :: !Unit, slWidths :: !(Map Int Sp)}

{- | The unit composed: its place in the book is given ('uIndex'), and is
written in no key, as the places in what is kept are from it; the lists
around it are numbered from 0, with the width of the innermost one.
-}
sealUnit :: Trace -> Map Int Sp -> Unit -> Sealed
sealUnit t widths u@(Unit kind label inlines sp look style _lists marker para rules stanza source frames index lang box context document columns boxes part) =
  Sealed
    (Unit kind' (outside t "label" label) inlines sp look (tracedStyle t True style) lists marker para (outside t "rules" rules) stanza source frames' index (outside t "language" lang) box (maybe Nothing (outside t "context of citations" . Just) context) (outside t "document" document) columns boxes part)
    (case reverse lists of i : _ -> Map.singleton i (innerOf widths u); [] -> Map.empty)
  where
    lists = zipWith const [0 ..] (uLists u)
    frames' = map (\(Frame _ k _) -> Frame 0 k Nothing) frames
    kind' = case kind of
      UTocEntry l at i w -> UTocEntry l (outside t "heading of an entry" at) i w
      k -> k

-- | A paragraph beside a figure: its rules, lists and frames are in its key as they are.
sealGrouped :: Trace -> Unit -> Unit
sealGrouped t u = (slUnit (sealUnit t Map.empty u)) {uRules = uRules u, uLists = uLists u, uFrames = uFrames u}

innerOf :: Map Int Sp -> Unit -> Sp
innerOf widths u = case reverse (uLists u) of
  lid : _ -> Map.findWithDefault 0 lid widths
  [] -> 0

-- | A hash of 128 bits (MD5): a cache is not attacked, and SHA-256 in Haskell is slow here.
hash128 :: ByteString -> ByteString
hash128 b = unsafePerformIO $ do
  Fingerprint h l <- BU.unsafeUseAsCStringLen b (\(p, n) -> fingerprintData (castPtr p) n)
  BI.create 16 (\q -> pokeByteOff q 0 (h :: Word64) >> pokeByteOff q 8 l)
{-# NOINLINE hash128 #-}
