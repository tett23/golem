-- | Print-content checks, using the PDF reader's lexer and stream decoder.
module Golem.Pdf.X4.Draw (drawings) where

import Control.Applicative ((<|>))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Either (lefts)
import Data.IntMap.Lazy qualified as IntMap
import Data.Maybe (fromMaybe, isJust, listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text.Encoding qualified as TE
import Golem.Pdf.Import (contentOperand, inlineImageParts, inspectionOperations)
import Golem.Pdf.Object
import Golem.Pdf.X4.Check
import Golem.Pdf.X4.Color
import Golem.Pdf.X4.Structure

data Graphic = Graphic
  { stroke :: !Obj,
    fill :: !Obj,
    strokeOverprint :: !Bool,
    fillOverprint :: !Bool,
    overprintMode :: !Bool,
    font :: !(Maybe Obj),
    textMode :: !Integer
  }

initial :: Graphic
initial = Graphic (OName "DeviceGray") (OName "DeviceGray") False False False Nothing 0

{- | Visit content under the resource dictionaries that apply to it. Reuse
decoded indirect streams and ICC profiles across pages. Keep the path
through the executing objects to diagnose recursive forms and patterns.
-}
drawings :: Objects -> Resolver -> Maybe Profile -> [PdfPage] -> [X4Problem]
drawings objects get intent = concatMap visitPage
  where
    prepared = IntMap.map (decodeObjectStream get) objects
    profiles = IntMap.mapWithKey (\ref _ -> readProfile False get (ORef ref)) objects
    stream raw =
      case objectNumber raw >>= (`IntMap.lookup` prepared) of
        Just decoded -> decoded
        Nothing -> decodeObjectStream get raw
    getProfile raw =
      fromMaybe (readProfile False get raw) (objectNumber raw >>= (`IntMap.lookup` profiles))
    visitPage p =
      let loc = pageLocation p
          dictionary = pageDictionary p
          context = pageResources p
          contents = case field "Contents" dictionary of
            Nothing -> []
            Just raw -> case get raw of
              Right ONull -> []
              Right (OArr parts) -> parts
              _ -> [raw]
          appearances = annotationAppearances get p
          checkRootPart [] = []
          checkRootPart [raw] = executeStream Set.empty loc context initial raw
          checkRootPart parts =
            case traverse stream parts of
              Left reason -> [cannotRead loc reason]
              Right chunks -> execute Set.empty loc context initial (BS.intercalate "\n" chunks)
       in groupSpace Set.empty loc context dictionary
            <> checkRootPart contents
            <> concatMap (executeStream Set.empty loc context initial) appearances

    executeStream path loc context saved raw =
      let ref = objectNumber raw
          at = withRef loc raw
          next = maybe path (`Set.insert` path) ref
       in if tooDeep path ref
            then [cannotRead at "描画の参照が循環しているか、深すぎます"]
            else case get raw of
              Left reason -> [cannotRead at reason]
              Right form ->
                let context' = fromMaybe context (field "Resources" form)
                 in groupSpace next at context' form <> case stream raw of
                      Left reason -> [cannotRead at reason]
                      Right bytes -> execute next at context' saved bytes

    execute path loc context saved bytes =
      case get context of
        Left reason -> [cannotRead loc reason]
        Right resources -> case inspectionOperations bytes of
          Nothing -> [cannotRead loc "内容のストリームに解釈できないトークンがあります"]
          Just ops ->
            let (_, _, findings) = foldl' run (saved, [], []) ops
                run (before, stack, found) (operator, rawArgs) =
                  let args = mapMaybe contentOperand rawArgs
                      arg = listToMaybe args
                      justInteger = case args of [OInt n] -> Just n; _ -> Nothing
                      report results = (before, stack, results <> found)
                      changed after = (after, stack, found)
                      resource family = arg >>= name >>= resourceRef resources family
                      plane f setting state = if f then state {fill = setting} else state {stroke = setting}
                      changeColor f setting = changed (plane f setting before)
                      strokeIssues = paint path loc resources (stroke before) (strokeOverprint before && overprintMode before)
                      fillIssues = paint path loc resources (fill before) (fillOverprint before && overprintMode before)
                      fillNoOverprint = paint path loc resources (fill before) False
                      combined = report (strokeIssues <> fillIssues)
                      applyGraphics ref =
                        case get ref of
                          Left reason -> report [unchecked "6.13" "extended-graphics-state" "拡張グラフィックス状態" (withRef loc ref) reason]
                          Right state -> (graphics before state, stack, graphicsRestrictions get (withRef loc ref) state <> softMask path (withRef loc ref) resources before state <> found)
                      missing family = [cannotRead loc (family <> " のリソースを引けません")]
                      textShows =
                        let parts = case args of
                              [OArr operands] -> mapMaybe string operands
                              _ -> maybe [] pure (listToMaybe (reverse (mapMaybe string args)))
                            mode = textMode before
                            modePaint =
                              [p | mode `elem` [0, 2, 4, 6], p <- fillIssues]
                                <> [p | mode `elem` [1, 2, 5, 6], p <- strokeIssues]
                         in if null parts then [] else textFont loc resources before parts <> modePaint
                      patternColor f =
                        let current = if f then fill before else stroke before
                            selected = listToMaybe (reverse args) >>= name >>= resourceRef resources "Pattern"
                         in case selected of
                              Just patternRef -> changeColor f (OArr [OName "SelectedPattern", current, patternRef])
                              Nothing -> changed before
                   in if Set.notMember operator operators
                        then report [issue "6.19" "undefined-operator" "内容のストリーム" loc ("PDF Reference にない演算子です: " <> TE.decodeLatin1 operator)]
                        else case operator of
                          "q" -> (before, before : stack, found)
                          "Q" -> case stack of after : rest -> (after, rest, found); [] -> report [cannotRead loc "Q に対応する q がありません"]
                          "g" -> changeColor True (OName "DeviceGray")
                          "G" -> changeColor False (OName "DeviceGray")
                          "rg" -> changeColor True (OName "DeviceRGB")
                          "RG" -> changeColor False (OName "DeviceRGB")
                          "k" -> changeColor True (OName "DeviceCMYK")
                          "K" -> changeColor False (OName "DeviceCMYK")
                          "cs" -> maybe (report (missing "色空間")) (changeColor True) arg
                          "CS" -> maybe (report (missing "色空間")) (changeColor False) arg
                          "scn" -> patternColor True
                          "SCN" -> patternColor False
                          "gs" -> maybe (report (missing "ExtGState")) applyGraphics (resource "ExtGState")
                          "S" -> report strokeIssues
                          "s" -> report strokeIssues
                          "f" -> report fillIssues
                          "F" -> report fillIssues
                          "f*" -> report fillIssues
                          "B" -> combined
                          "B*" -> combined
                          "b" -> combined
                          "b*" -> combined
                          "Tf" -> changed before {font = resource "Font"}
                          "Tr" -> changed before {textMode = fromMaybe (textMode before) justInteger}
                          "Tj" -> report textShows
                          "TJ" -> report textShows
                          "'" -> report textShows
                          "\"" -> report textShows
                          "Do" -> report $ maybe (missing "XObject") (xobject path loc resources before (fillIssues, fillNoOverprint)) (resource "XObject")
                          "sh" -> report $ maybe (missing "Shading") (shading path loc resources) (resource "Shading")
                          "BI" -> report $ case rawArgs of
                            [part]
                              | Just (dict, body) <- inlineImageParts part ->
                                  let image = OStream (map (fmap inlineValue) dict) body
                                   in streamRestrictions get loc image <> imageSpace path loc resources fillIssues image
                            _ -> [cannotRead loc "インライン画像の辞書を読めません"]
                          "ri" -> report $ intentRestrictions get "RI" loc (ODict [("RI", fromMaybe ONull arg)])
                          _ -> changed before
             in findings

    resourceRef context family key =
      field family context >>= resolved >>= field key
    resolved = either (const Nothing) Just . get

    withRef loc raw = loc {locationObject = objectNumber raw <|> locationObject loc}
    tooDeep path ref = Set.size path >= 128 || maybe False (`Set.member` path) ref
    cannotRead = unchecked "6.19" "content-stream" "内容のストリーム"
    cannotColor = unchecked "6.4.3" "print-colour-space" "印刷用の色空間"

    groupSpace path loc context obj =
      case field "Group" obj of
        Just raw -> case get raw of
          Left reason -> [unchecked "6.20" "group-colour-space" "透明グループ" loc reason]
          Right group -> maybe [] (\cs -> paint path (withRef loc raw) context cs False) (field "CS" group)
        Nothing -> []

    graphics old state =
      let strokeFlag = field "OP" state >>= resolved >>= asBool
          fillFlag = field "op" state >>= resolved >>= asBool
          mode = field "OPM" state >>= resolved >>= asInt
          setFont = field "Font" state >>= resolved >>= array >>= listToMaybe
       in old
            { strokeOverprint = fromMaybe (strokeOverprint old) strokeFlag,
              fillOverprint = fromMaybe (fillOverprint old) (fillFlag <|> strokeFlag),
              overprintMode = maybe (overprintMode old) (== 1) mode,
              font = setFont <|> font old
            }
    asBool (OBool a) = Just a
    asBool _ = Nothing
    asInt (OInt i) = Just i
    asInt _ = Nothing

    softMask path loc context saved obj =
      case field "SMask" obj >>= resolved >>= field "G" of
        Just form -> executeStream path loc context saved form
        Nothing -> []

    xobject path loc resources saved (mask, _plain) raw =
      let l = withRef loc raw
       in case get raw of
            Left reason -> [cannotRead l reason]
            Right obj -> case nameAt get "Subtype" obj of
              Just "Form" -> streamRestrictions get l obj <> executeStream path loc resources saved raw
              Just "Image" ->
                streamRestrictions get l obj
                  <> imageSpace path l resources mask obj
                  <> concatMap (imageMask path l resources obj) ["SMask", "Mask"]
              Just "PS" -> streamRestrictions get l obj
              _ -> [cannotRead l "XObject の種類を読めません"]
    imageMask path loc resources image key =
      case field key image of
        Just raw -> case get raw of
          Left reason -> [cannotRead (withRef loc raw) reason]
          Right obj@OStream {} -> streamRestrictions get (withRef loc raw) obj <> imageSpace path (withRef loc raw) resources [] obj
          _ -> []
        Nothing -> []
    imageSpace path loc resources mask obj
      | (field "ImageMask" obj >>= resolved) == Just (OBool True) = mask
      | otherwise = case field "ColorSpace" obj of
          Just cs -> paint path loc resources cs False
          Nothing -> [cannotColor loc "画像の色空間を特定できません"]
    shading path loc resources raw =
      case get raw of
        Right obj -> maybe [cannotColor at "シェーディングの色空間がありません"] (\cs -> paint path at resources cs False) (field "ColorSpace" obj)
        Left reason -> [cannotColor at reason]
      where
        at = withRef loc raw

    paint path loc context = checkSpace path Set.empty 0 loc (fromMaybe (ODict []) (resolved context))
    checkSpace path seen depth loc resources raw overprinting
      | depth >= (128 :: Int) || Set.member (Left (objectNumber raw)) seen && isJust (objectNumber raw) =
          [cannotColor loc "色空間の参照が循環しているか、深すぎます"]
      | otherwise =
          case get raw of
            Left reason -> [cannotColor loc reason]
            Right v ->
              let next = checkSpace path (Set.insert (Left (objectNumber raw)) seen) (depth + 1) loc resources
                  device n fallback =
                    case resourceRef resources "ColorSpace" fallback of
                      Just alternate
                        | Set.notMember (Right fallback) seen ->
                            checkSpace path (Set.insert (Right fallback) seen) (depth + 1) loc resources alternate overprinting
                      _ ->
                        [ issue "6.4.3.2" "device-colour-space" "デバイス色空間" loc (n <> " は出力インテントの色空間と一致しません")
                        | Just output <- [intent],
                          profileSpace output /= n,
                          not (profileSpace output == "DeviceCMYK" && n == "DeviceGray")
                        ]
                  namesValid colorant =
                    [issue "6.6" "colorant-name-encoding" "色材名" loc "色材名が UTF-8 の文字列ではありません" | not (validName colorant)]
               in case v of
                    OName "DeviceGray" -> device "DeviceGray" "DefaultGray"
                    OName "DeviceRGB" -> device "DeviceRGB" "DefaultRGB"
                    OName "DeviceCMYK" -> device "DeviceCMYK" "DefaultCMYK"
                    OName "Pattern" -> []
                    OName n
                      | Set.member (Right n) seen -> [cannotColor loc "色空間名の参照が循環しています"]
                      | Just value <- resourceRef resources "ColorSpace" n ->
                          checkSpace path (Set.insert (Right n) seen) (depth + 1) loc resources value overprinting
                    OArr [OName "ICCBased", ref] -> colorProfile loc ref overprinting
                    OArr (OName "Indexed" : base : _) -> next base overprinting
                    OArr [OName "Pattern", base] -> next base overprinting
                    OArr [OName "SelectedPattern", cs, ref] -> next cs overprinting <> drawPattern path loc resources ref
                    OArr [OName "Separation", colorant, alternate, _] -> namesValid colorant <> next alternate False
                    OArr (OName "DeviceN" : OArr colorants : alternate : _) ->
                      concatMap namesValid colorants <> next alternate False <> [unchecked "6.4.3.4" "devicen-attributes" "DeviceN" loc "DeviceN の色材と印刷条件の整合は検査できません"]
                    OArr (OName n : _) | n `elem` ["CalGray", "CalRGB", "Lab"] -> []
                    _ -> [cannotColor loc "色空間を解釈できません"]

    colorProfile loc raw overprinting =
      case getProfile raw of
        Left (skipped, reason) ->
          [(if skipped then unchecked else issue) "6.4.3.3" "print-icc-profile" "印刷用の ICC プロファイル" (withRef loc raw) reason]
        Right p ->
          [issue "6.4.3.3" "same-cmyk-profile" "印刷用の ICC プロファイル" (withRef loc raw) "出力インテントと同じ CMYK プロファイルを描画に使用しています" | Just out <- [intent], profileMatches p out]
            <> [issue "6.4.3.3" "icc-overprint-mode" "印刷用の ICC プロファイル" (withRef loc raw) "CMYK 出力で ICCBased の四成分色にオーバープリントする場合、OPM は 0 です" | Just out <- [intent], profileSpace out == "DeviceCMYK", profileSpace p == "DeviceCMYK", overprinting]
    drawPattern path loc resources raw =
      case get raw of
        Right obj -> case field "PatternType" obj >>= resolved of
          Just (OInt 1) -> executeStream path loc resources initial raw
          Just (OInt 2) -> maybe [cannotColor loc "シェーディングパターンに Shading がありません"] (shading path loc resources) (field "Shading" obj)
          _ -> [cannotColor loc "パターンの種類を読めません"]
        Left reason -> [cannotColor (withRef loc raw) reason]

    textFont loc _ before pieces =
      case font before of
        Nothing -> [unchecked "6.5" "print-font" "フォント" loc "テキストのフォントが見つかりません"]
        Just raw ->
          let at = withRef loc raw
           in case get raw of
                Left reason -> [unchecked "6.5" "print-font" "フォント" at reason]
                Right f ->
                  case descendant f of
                    Left reason -> [unchecked "6.5.1" "font-embedding-input" "フォントの埋め込み" at reason]
                    Right mainFont ->
                      let fontName = fromMaybe "名前のないフォント" (fontNameText f <|> fontNameText mainFont)
                          nameIssues =
                            [issue "6.6" "font-name-encoding" "フォント名" at "フォント名が UTF-8 の文字列ではありません" | obj <- [f, mainFont], Just rawNameObj <- [field "BaseFont" obj >>= resolved], not (validName rawNameObj)]
                          embeddingIssues =
                            if nameAt get "Subtype" f == Just "Type3" || textMode before == 3
                              then []
                              else embedding at fontName mainFont
                       in embeddingIssues <> nameIssues <> glyphRestrictions at f mainFont pieces
      where
        fontNameText o = nameAt get "BaseFont" o >>= either (const Nothing) Just . TE.decodeUtf8' . rawName
        descendant f
          | nameAt get "Subtype" f /= Just "Type0" = Right f
          | otherwise = case field "DescendantFonts" f of
              Nothing -> Left "複合フォントに DescendantFonts がありません"
              Just raw ->
                get raw >>= \case
                  OArr [ref] -> get ref
                  _ -> Left "DescendantFonts を一つの CID フォントとして読み取れません"
        embedding at fontName mainFont = case traverse get (field "FontDescriptor" mainFont) of
          Left reason -> [skip reason]
          Right descriptor ->
            let programs = [get program | desc <- maybe [] pure descriptor, key <- ["FontFile", "FontFile2", "FontFile3"], Just program <- [field key desc]]
             in if any presentProgram programs
                  then []
                  else case lefts programs of
                    [] -> [issue "6.5.1" "font-not-embedded" "フォントの埋め込み" at fontName]
                    failures -> map skip failures
          where
            skip = unchecked "6.5.1" "font-embedding-input" "フォントの埋め込み" at
            presentProgram (Right (OStream _ dataBytes)) = not (BS.null dataBytes)
            presentProgram _ = False
    glyphRestrictions loc f mainFont pieces =
      let bad = issue "6.5.2" "glyph-notdef" "欠落グリフ" loc "テキストの描画が .notdef を参照しています"
          skip = unchecked "6.5.2" "glyph-resolution" "欠落グリフ" loc
       in case nameAt get "Subtype" f of
            Just "Type0"
              | nameAt get "Encoding" f `elem` [Just "Identity-H", Just "Identity-V"] ->
                  let codes (a : b : rest) = (fromIntegral a * 256 + fromIntegral b) : codes rest
                      codes _ = []
                      cids = concatMap (codes . BS.unpack) pieces
                      identity = [bad | 0 `elem` cids]
                      oddCode = [skip "二バイトの文字コードを読み切れません" | any (odd . BS.length) pieces]
                   in oddCode <> case field "CIDToGIDMap" mainFont of
                        Nothing -> identity
                        Just raw -> case get raw of
                          Left reason -> [skip reason]
                          Right (OName "Identity") -> identity
                          Right OStream {} -> case stream raw of
                            Left reason -> [skip reason]
                            Right bytes ->
                              [bad | any (\cid -> BS.take 2 (BS.drop (cid * 2) bytes) == "\0\0") cids]
                                <> [skip "CIDToGIDMap に描画した CID の対応がありません" | any (>= BS.length bytes `div` 2) cids]
                          _ -> [skip "CIDToGIDMap を解釈できません"]
              | otherwise -> [skip "Identity-H または Identity-V 以外の CMap は検査できません"]
            _
              | Just enc <- field "Encoding" f >>= resolved,
                Just (OArr differences) <- field "Differences" enc >>= resolved ->
                  let defs = reverse (snd (foldl' enumerate (-1, []) differences))
                      enumerate (_, acc) (OInt n) = (n, acc)
                      enumerate (n, acc) (OName glyph) = (n + 1, (n, glyph) : acc)
                      enumerate state _ = state
                   in [bad | any (BS.any (\code -> lookup (toInteger code) defs == Just ".notdef")) pieces]
            _ -> [skip "単純フォントのグリフ名を検査できません"]

validName :: Obj -> Bool
validName (OName n) = either (const False) (const True) (TE.decodeUtf8' (rawName n))
validName _ = False

-- inline image operands cannot contain indirect references.
inlineValue :: ObjOf r -> Obj
inlineValue = \case
  OArr xs -> OArr (map inlineValue xs)
  ODict kv -> ODict (map (fmap inlineValue) kv)
  OStream kv bytes -> OStream (map (fmap inlineValue) kv) bytes
  ORef _ -> ONull
  OName n -> OName n
  OInt n -> OInt n
  OReal n -> OReal n
  OStr n -> OStr n
  OHex n -> OHex n
  OBool n -> OBool n
  ONull -> ONull

-- PDF Reference, Appendix A. The inline-image tokenizer emits BI with
-- the whole dictionary and data; ID and EI are delimiters in that operand.
operators :: Set ByteString
operators =
  Set.fromList
    [ "b",
      "b*",
      "B",
      "B*",
      "BDC",
      "BI",
      "BMC",
      "BT",
      "BX",
      "c",
      "cm",
      "CS",
      "cs",
      "d",
      "d0",
      "d1",
      "Do",
      "DP",
      "EMC",
      "ET",
      "EX",
      "f",
      "F",
      "f*",
      "G",
      "g",
      "gs",
      "h",
      "i",
      "j",
      "J",
      "K",
      "k",
      "l",
      "m",
      "M",
      "MP",
      "n",
      "q",
      "Q",
      "re",
      "RG",
      "rg",
      "ri",
      "s",
      "S",
      "SC",
      "sc",
      "SCN",
      "scn",
      "sh",
      "T*",
      "Tc",
      "Td",
      "TD",
      "Tf",
      "Tj",
      "TJ",
      "TL",
      "Tm",
      "Tr",
      "Ts",
      "Tw",
      "Tz",
      "v",
      "w",
      "W",
      "W*",
      "y",
      "'",
      "\""
    ]
