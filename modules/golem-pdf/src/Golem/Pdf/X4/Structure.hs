-- | Page tree and dictionary checks for PDF/X-4.
module Golem.Pdf.X4.Structure
  ( PdfPage (..),
    pages,
    pageRestrictions,
    documentRestrictions,
    streamRestrictions,
    intentRestrictions,
    graphicsRestrictions,
    annotationAppearances,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (guard)
import Data.IntMap.Strict qualified as IntMap
import Data.Maybe (fromMaybe, isNothing, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Pdf.Object
import Golem.Pdf.X4.Check

data PdfPage = PdfPage
  { pageLocation :: !Location,
    pageDictionary :: !Obj,
    pageResources :: !Obj,
    pageMedia :: !(Maybe Obj),
    pageCrop :: !(Maybe Obj)
  }

pages :: Resolver -> Location -> Obj -> ([PdfPage], [X4Problem])
pages get loc catalog =
  case field "Pages" catalog of
    Nothing -> ([], [bad loc "カタログに Pages がありません"])
    Just root ->
      let (built, errors) = collect Set.empty 0 inherited root
          numbered = zipWith (\n p -> p {pageLocation = (pageLocation p) {locationPage = Just n}}) [1 ..] built
       in (numbered, errors)
  where
    inherited = PdfPage loc (ODict []) (ODict []) Nothing Nothing
    bad = unchecked "6.12" "page-tree" "ページツリー"
    collect seen depth inh raw
      | depth >= (128 :: Int) = ([], [bad here "ページツリーの参照が深すぎます"])
      | maybe False (`Set.member` seen) ref = ([], [bad here "ページツリーが循環しています"])
      | otherwise = case get raw of
          Left reason -> ([], [bad here reason])
          Right obj ->
            let inherited' = PdfPage here obj (fromMaybe (pageResources inh) (field "Resources" obj)) (field "MediaBox" obj <|> pageMedia inh) (field "CropBox" obj <|> pageCrop inh)
             in case nameAt get "Type" obj of
                  Just "Page" -> ([inherited'], [])
                  Just "Pages" -> case field "Kids" obj of
                    Just children' -> case get children' of
                      Right (OArr xs) -> foldMap (collect (maybe seen (`Set.insert` seen) ref) (depth + 1) inherited') xs
                      Left reason -> ([], [bad here reason])
                      _ -> ([], [bad here "Kids が配列ではありません"])
                    Nothing -> ([], [bad here "ページツリーに Kids がありません"])
                  _ -> ([], [bad here "ページツリーに Page または Pages 以外のオブジェクトがあります"])
      where
        ref = objectNumber raw
        here = Location (ref <|> locationObject (pageLocation inh)) Nothing

pageRestrictions :: Resolver -> PdfPage -> [X4Problem]
pageRestrictions get p =
  mediaIssues
    <> trimIssues
    <> concatMap (uncurry invalid) present
    <> [issue "6.12" "page-box-containment" "ページのボックス" loc (inner <> " が " <> outer <> " の外に出ています") | (inner, outer) <- ordered, Just a <- [decoded inner], Just b <- [decoded outer], not (inside a b)]
    <> annotations
    <> actions get loc o
    <> [issue "6.22" "page-presentation" "代替プレゼンテーション" loc "ページに PresSteps は指定できません" | containsKey "PresSteps" o]
  where
    loc = pageLocation p
    o = pageDictionary p
    media = pageMedia p
    crop = pageCrop p
    bleed = field "BleedBox" o
    trim = field "TrimBox" o
    art = field "ArtBox" o
    present = mapMaybe (\(key, value) -> (key,) <$> value) [("MediaBox", media), ("CropBox", crop), ("BleedBox", bleed), ("TrimBox", trim), ("ArtBox", art)]
    decoded k = lookup k present >>= box get
    ordered =
      [(inner, "MediaBox") | inner <- ["CropBox", "BleedBox", "TrimBox", "ArtBox"]]
        <> [(inner, "CropBox") | inner <- ["BleedBox", "TrimBox", "ArtBox"]]
        <> [(inner, "BleedBox") | inner <- ["TrimBox", "ArtBox"]]
    mediaIssues = [issue "6.12" "page-media-box" "MediaBox" loc "ページの MediaBox がありません" | isNothing media]
    trimIssues =
      [issue "6.12" "page-trim-art-box" "TrimBox または ArtBox" loc "TrimBox または ArtBox を一つだけ指定します" | isNothing trim == isNothing art]
    invalid label raw =
      [unchecked "6.12" "page-box-value" label loc "四座標を読み取れません" | isNothing (box get raw)]
    annotations = case field "Annots" o of
      Nothing -> []
      Just xs -> case get xs of
        Right (OArr values) -> concatMap checkAnnotation values
        Left reason -> [unchecked "6.17" "annotation-rect" "注釈の矩形" loc reason]
        _ -> [unchecked "6.17" "annotation-rect" "注釈の矩形" loc "Annots が配列ではありません"]
    checkAnnotation raw =
      let l = loc {locationObject = objectNumber raw <|> locationObject loc}
       in case get raw of
            Left reason -> [unchecked "6.17" "annotation-rect" "注釈の矩形" l reason]
            Right obj ->
              let subtype = nameAt get "Subtype" obj
                  artOrTrim = trim <|> art
                  boundary = if subtype == Just "PrinterMark" then artOrTrim else bleed <|> artOrTrim
                  rectIssues
                    | subtype == Just "TrapNet" = []
                    | otherwise = case (field "Rect" obj >>= box get, boundary >>= box get) of
                        (Just a, Just b) -> [issue "6.17" "annotation-rect" "注釈の矩形" l (if subtype == Just "PrinterMark" then printerMarkOverlap else "注釈が印刷領域に重なっています") | overlaps a b]
                        (Nothing, _) -> [issue "6.17" "annotation-rect" "注釈の矩形" l "注釈に有効な Rect がありません"]
                        _ -> [unchecked "6.17" "annotation-rect" "注釈の矩形" l "注釈と比較するボックスを特定できません"]
               in rectIssues <> actions get l obj
    overlaps (l, b, r, t) (l', b', r', t') =
      (max l l' < min r r' && max b b' < min t t')
        || any (\(x, y) -> l' < x && x < r' && b' < y && y < t') [(l, b), (l, t), (r, b), (r, t)]

{- | Print appearances per 6.1.3. The regular annotation appearances are
deliberately excluded; their resources are not inputs to paint checks.
-}
annotationAppearances :: Resolver -> PdfPage -> [Obj]
annotationAppearances get p = do
  ref <- maybe [] pure (field "Annots" (pageDictionary p))
  Right (OArr annotations) <- [get ref]
  raw <- annotations
  Right annot <- [get raw]
  Just subtype <- [nameAt get "Subtype" annot]
  guard (subtype `elem` ["PrinterMark", "TrapNet"])
  Right appearance <- [get =<< maybe (Left "") Right (field "AP" annot)]
  Just normal <- [field "N" appearance]
  case get normal of
    Right (ODict states) -> maybe (map snd states) (\st -> maybe [] pure (lookup st states)) (nameAt get "AS" annot)
    _ -> [normal]

documentRestrictions :: Objects -> Resolver -> Location -> Obj -> Obj -> [PdfPage] -> [X4Problem]
documentRestrictions objects get loc catalog trailer documentPages =
  actions get loc catalog
    <> catalogIssues
    <> walkOutlines
    <> [issue "6.15" "encryption" "暗号化" file "トレーラーに Encrypt が指定されています" | containsKey "Encrypt" trailer]
    <> concatMap checkTop (IntMap.toAscList objects)
  where
    file = Location Nothing Nothing
    withRef l raw = l {locationObject = objectNumber raw <|> locationObject l}
    catalogIssues =
      inspect "Perms" "6.15" "access-control" "権限辞書" "Perms には UR と UR3 だけを指定できます" (any ((`notElem` ["UR", "UR3"]) . fst) . fields)
        <> inspect "Names" "6.18" "javascript" "JavaScript" "文書の名前辞書に JavaScript が指定されています" (containsKey "JavaScript")
        <> inspect "Names" "6.22" "alternate-presentation" "代替プレゼンテーション" "文書の名前辞書に AlternatePresentations は指定できません" (containsKey "AlternatePresentations")
        <> inspect "AcroForm" "6.26" "xfa" "XFA" "AcroForm に XFA は指定できません" (containsKey "XFA")
    inspect key clause rule label description violates = case field key catalog of
      Nothing -> []
      Just raw ->
        let at = withRef loc raw
            skip = unchecked clause rule label at
         in case get raw of
              Left reason -> [skip reason]
              Right obj@ODict {} -> [issue clause rule label at description | violates obj]
              Right ONull -> []
              _ -> [skip (key <> " が辞書ではありません")]
    walkOutlines = snd $ maybe (Set.empty, []) (walk Set.empty) (field "Outlines" catalog)
    walk seen raw
      | maybe False (`Set.member` seen) ref = (seen, [])
      | otherwise = case get raw of
          Left reason -> (seen, [unchecked "6.18" "action" "しおり" l reason])
          Right obj ->
            let (final, children') = foldl' visit (maybe seen (`Set.insert` seen) ref, []) (mapMaybe (`field` obj) ["First", "Next"])
             in (final, actions get l obj <> children')
      where
        ref = objectNumber raw
        l = withRef loc raw
        visit (seen', found) child = let (newSeen, more) = walk seen' child in (newSeen, found <> more)
    annotationObjects =
      [ annot
      | page <- documentPages,
        Just annots <- [field "Annots" (pageDictionary page)],
        Right (OArr refs) <- [get annots],
        raw <- refs,
        Right annot <- [get raw]
      ]
    hasNonPrintAppearance obj =
      obj `elem` annotationObjects
        && nameAt get "Subtype" obj `notElem` [Just "PrinterMark", Just "TrapNet"]
        && containsKey "AP" obj
    nonAppearanceFields obj =
      if containsKey "AP" obj && hasNonPrintAppearance obj
        then filter ((/= "AP") . fst) (fields obj)
        else fields obj
    appearanceRoots = [ap | annotation <- annotationObjects, hasNonPrintAppearance annotation, Just ap <- [field "AP" annotation]]
    excluded = reachable fields appearanceRoots `Set.difference` reachable nonAppearanceFields [trailer]
    reachable descend = visit Set.empty
      where
        visit seen [] = seen
        visit seen (obj : todo) = case obj of
          ORef ref
            | Set.notMember ref seen ->
                visit (Set.insert ref seen) (maybe todo (: todo) (IntMap.lookup ref objects))
          ORef _ -> visit seen todo
          OArr xs -> visit seen (xs <> todo)
          _ -> visit seen (map snd (descend obj) <> todo)
    checkTop (n, obj)
      | Set.member n excluded = []
      | otherwise = objectsInside (Location (Just n) Nothing) obj
    objectsInside l obj =
      let checks =
            [issue "6.18" "action" "アクション" l "アクション辞書が指定されています" | roleAt get "Type" "Action" obj]
              <> [issue "6.7" "external-file-specification" "ファイル仕様" l "ファイル仕様には埋め込みファイルを指定します" | roleAt get "Type" "Filespec" obj, not (containsKey "EF" obj)]
              <> case obj of
                OStream {} -> streamRestrictions get l obj
                _ -> []
       in checks <> case obj of
            OArr xs -> concatMap (objectsInside l) xs
            _ -> concatMap (objectsInside l . snd) (nonAppearanceFields obj)

actions :: Resolver -> Location -> Obj -> [X4Problem]
actions get l obj =
  concatMap check (mapMaybe (\key -> (key,) <$> field key obj) ["A", "AA", "OpenAction"])
  where
    check (slot, raw) =
      let location = l {locationObject = objectNumber raw <|> locationObject l}
       in case get raw of
            Left reason -> [unchecked "6.18" "action" "アクション" location reason]
            Right (OArr _) | slot == "OpenAction" -> [] -- an explicit destination is allowed
            Right (ODict kv) | slot == "AA" && null kv -> []
            Right (ODict _) -> [issue "6.18" "action" "アクション" location (slot <> " にアクションが指定されています")]
            _ -> [unchecked "6.18" "action" "アクション" location (slot <> " の値を解釈できません")]

streamRestrictions :: Resolver -> Location -> Obj -> [X4Problem]
streamRestrictions get loc obj =
  [issue "6.7" "external-stream" "外部ストリーム" loc "ストリーム辞書に外部ファイル F は指定できません" | containsKey "F" obj]
    <> [issue "6.7" "opi" "OPI" loc "画像またはフォームに OPI は指定できません" | subtype `elem` [Just "Form", Just "Image"], containsKey "OPI" obj]
    <> [issue "6.7" "reference-xobject" "Ref" loc "フォームに Ref は指定できません" | subtype == Just "Form", containsKey "Ref" obj]
    <> [issue "6.14" "postscript-xobject" "PostScript XObject" loc "PostScript XObject は指定できません" | subtype == Just "PS"]
    <> [issue "6.14" "postscript-xobject" "PostScript XObject" loc subtype2PostScript | subtype == Just "Form", roleAt get "Subtype2" "PS" obj]
    <> [issue "6.8" "stream-filter" "ストリームのフィルター" loc ("使えないフィルターです: " <> f) | Right fs <- [filters], f <- fs, f `notElem` allowedFilters]
    <> [unchecked "6.8" "stream-filter" "ストリームのフィルター" loc reason | Left reason <- [filters]]
    <> (if subtype == Just "Image" then intentRestrictions get "Intent" loc obj else [])
  where
    subtype = nameAt get "Subtype" obj
    filters =
      case field "Filter" obj of
        Nothing -> Right []
        Just raw ->
          get raw >>= \case
            ONull -> Right []
            OName n -> Right [n]
            OArr xs -> traverse (\x -> get x >>= maybe (Left "Filter 配列にフィルター名以外の値があります") Right . name) xs
            _ -> Left "Filter を読み取れません"
    allowedFilters = ["ASCIIHexDecode", "ASCII85Decode", "FlateDecode", "RunLengthDecode", "CCITTFaxDecode", "JBIG2Decode", "DCTDecode", "JPXDecode"]

renderingIntents :: [Text]
renderingIntents = ["AbsoluteColorimetric", "RelativeColorimetric", "Saturation", "Perceptual"]

intentRestrictions :: Resolver -> Text -> Location -> Obj -> [X4Problem]
intentRestrictions get key loc obj =
  [issue "6.23" "rendering-intent" "レンダリングインテント" loc "PDF Reference で定義される四つのレンダリングインテントから選びます" | containsKey key obj, maybe True (`notElem` renderingIntents) (nameAt get key obj)]

graphicsRestrictions :: Resolver -> Location -> Obj -> [X4Problem]
graphicsRestrictions get loc obj =
  concatMap (\key -> [bad "extended-graphics-state" (key <> " は指定できません") | containsKey key obj]) ["TR", "HTP"]
    <> [bad "graphics-transfer" "TR2 には Default だけを指定できます" | containsKey "TR2" obj, not (roleAt get "TR2" "Default" obj)]
    <> halftone
    <> intentRestrictions get "RI" loc obj
    <> blend
  where
    bad rule = issue "6.13" rule "拡張グラフィックス状態" loc
    halftone = case field "HT" obj of
      Nothing -> []
      Just raw -> case get raw of
        Right (OName "Default") -> []
        Right ht ->
          [bad "halftone-type" "HalftoneType には 1 または 5 を指定します" | (field "HalftoneType" ht >>= either (const Nothing) Just . get) `notElem` [Just (OInt 1), Just (OInt 5)]]
            <> [bad "halftone-name" "HalftoneName は指定できません" | containsKey "HalftoneName" ht]
        Left reason -> [unchecked "6.13" "halftone-type" "ハーフトーン" loc reason]
    blend =
      [ issue "6.20" "blend-mode" "ブレンドモード" loc "PDF Reference で定義されていないブレンドモードです"
      | let acceptable r = either (const False) (maybe False (`elem` blendModes) . name) (get r),
        Just raw <- [field "BM" obj],
        not (case get raw of Right (OArr modes) -> not (null modes) && all acceptable modes; _ -> acceptable raw)
      ]
    blendModes = ["Normal", "Compatible", "Multiply", "Screen", "Overlay", "Darken", "Lighten", "ColorDodge", "ColorBurn", "HardLight", "SoftLight", "Difference", "Exclusion", "Hue", "Saturation", "Color", "Luminosity"]
