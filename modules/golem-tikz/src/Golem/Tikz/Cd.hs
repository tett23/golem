{- | PROTOTYPE (proto-math branch): tikz-cd read into TikZ, as the library
does: a matrix of math nodes named tikzcd, and a path @to@ for each
@\\arrow@. The sizes are tikz-cd's defaults (tikzlibrarycd.code.tex): row
sep 1.8em, column sep 2.4em, cells with an inner xsep of 1ex and ysep of
0.85ex centred on the math axis, labels in script style with an inner sep
of 0.5ex, the cm tips.
-}
module Golem.Tikz.Cd
  ( tikzcdSource,
    tikzcdBaseline,
  )
where

import Control.Monad (when)
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isSpace)
import Data.Either (fromRight)
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Tikz.Text

data Arrow = Arrow
  { aRow :: !Int,
    aCol :: !Int,
    aDRow :: !Int,
    aDCol :: !Int,
    aStart :: !Text,
    aEnd :: !Text,
    aPath :: ![Text],
    aTo :: ![Text],
    aLabelAll :: ![Text],
    aLabels :: ![(Text, [Text])],
    aDouble :: !Bool,
    aPhantom :: !Bool,
    aShift :: !Double,
    aStartAnchor :: !Text,
    aEndAnchor :: !Text,
    -- | from= and to=: a cell (i-j) or a named label in place of the cells
    aFromName :: !Text,
    aToName :: !Text,
    aHasRelDir :: !Bool
  }

-- | The options of a tikz-cd diagram, and what follows them.
tikzcdOptions :: Text -> Maybe ([Text], Text)
tikzcdOptions src = do
  rest <- T.stripPrefix "\\begin{tikzcd}" (T.strip src)
  let (o, body) = bracket (T.stripStart rest)
  pure (map T.strip (filter (not . T.null . T.strip) (topSplit ',' o)), body)

-- | The value of the last @baseline@ of the options of a tikz-cd diagram, 'Nothing' inside for one without a value (root ADR 0786).
tikzcdBaseline :: Text -> Maybe (Maybe Text)
tikzcdBaseline src =
  listToMaybe
    [ if T.null v then Nothing else Just (T.strip (T.drop 1 v))
    | (globals, _) <- maybe [] pure (tikzcdOptions src),
      (k, v) <- map (T.breakOn "=") (reverse globals),
      T.strip k == "baseline"
    ]

-- | The TikZ statements of a tikz-cd diagram, given the size of the type.
tikzcdSource :: Double -> Text -> Either Text Text
tikzcdSource fs src = do
  (globals, rest1) <- maybe (Left "tikzcd の始まりがありません") pure (tikzcdOptions src)
  let body = fst (T.breakOn "\\end{tikzcd}" rest1)
  (rowSep, colSep, arrowExtra, labelExtra, cellExtra) <- foldl' (\acc g -> acc >>= global g) (Right (sepOf "normal" True, sepOf "normal" False, [], [], [])) globals
  let ampersand = any ("ampersand replacement" `T.isPrefixOf`) globals
      body' = if ampersand then T.replace "\\&" "\x1" body else body
      rows = splitRows body'
      cellsArrows = [[cellOf i j (if ampersand then T.replace "\x1" "&" c else c) | (j, c) <- zip [1 ..] (splitCells ampersand r)] | (i, r) <- zip [1 ..] rows]
  arrows <- concat <$> traverse snd (concat cellsArrows)
  definedNames <- collectNames arrows
  mapM_ (validateArrow definedNames) arrows
  let cellTexts = [[t | (t, _) <- row] | row <- cellsArrows]
      cellRows = [T.intercalate " & " [if T.null (T.strip c) then "{}" else c | c <- row] | row <- cellTexts]
      matrix =
        "\\matrix[matrix of math nodes, row sep="
          <> pt rowSep
          <> ", column sep="
          <> pt colSep
          <> ", nodes={asymmetrical rectangle, inner xsep="
          <> pt ex
          <> ", inner ysep="
          <> pt (ex * 0.85)
          <> T.concat [", " <> c | c <- cellExtra]
          <> "}] (tikzcd) {"
          <> T.intercalate " \\\\ " cellRows
          <> " \\\\ };\n"
      preNodes = T.concat [preNodeSource arrowExtra labelExtra a | a <- arrows, any (hasName . snd) (aLabels a)]
  pure (matrix <> preNodes <> T.concat (map (arrowSource arrowExtra labelExtra) arrows))
  where
    ex = 0.43 * fs
    em = fs
    pt x = T.pack (show x) <> "pt"
    sepOf :: Text -> Bool -> Double
    sepOf name isRow = case name of
      "huge" -> (if isRow then 3.6 else 4.8) * em
      "large" -> (if isRow then 2.7 else 3.6) * em
      "normal" -> (if isRow then 1.8 else 2.4) * em
      "scriptsize" -> (if isRow then 1.35 else 1.8) * em
      "small" -> (if isRow then 0.9 else 1.2) * em
      "tiny" -> (if isRow then 0.45 else 0.6) * em
      _ -> 0
    sepVal v isRow
      | v `elem` ["huge", "large", "normal", "scriptsize", "small", "tiny"] = Right (sepOf v isRow)
      | otherwise = dimen v
    global g acc@(rs, cs, ae, le, ce) =
      let (k, v0) = T.breakOn "=" g
          v = unbrace (T.strip (T.drop 1 v0))
       in case T.strip k of
            "row sep" -> let upd x = (x, cs, ae, le, ce) in upd <$> sepVal v True
            "column sep" -> let upd x = (rs, x, ae, le, ce) in upd <$> sepVal v False
            "sep" -> (\x y -> (x, y, ae, le, ce)) <$> sepVal v True <*> sepVal v False
            "arrows" -> Right (rs, cs, ae <> [v], le, ce)
            "labels" -> Right (rs, cs, ae, le <> [v], ce)
            "cells" -> Right (rs, cs, ae, le, ce <> [maybe v unbrace (T.stripPrefix "nodes=" (T.strip v))])
            "ampersand replacement" -> Right acc
            "cramped" -> Right acc
            "baseline" -> Right acc
            "math mode" -> Right acc
            "background color" -> Right acc
            _ -> Left ("tikzcd のオプションを知りません: " <> T.strip k)
    -- a cell's text and its arrows
    cellOf :: Int -> Int -> Text -> (Text, Either Text [Arrow])
    cellOf i j c =
      let (txt, specs) = extract c
       in (txt, traverse (arrowOf i j) specs)
    extract = go' ""
      where
        go' acc t = case T.breakOn "\\ar" t of
          (a, b)
            | T.null b -> (acc <> a, [])
            | otherwise ->
                let afterName = fromMaybe (T.drop 3 b) (T.stripPrefix "\\arrow" b)
                 in case T.uncons (T.stripStart afterName) of
                      Just ('[', _) ->
                        let (o, rest) = bracket (T.stripStart afterName)
                            (txt, more) = go' (acc <> a) rest
                         in (txt, o : more)
                      Just ('{', _) ->
                        -- the old form \arrow{dir}{label}
                        let (d, r1) = fromRight ("", "") (braced (T.stripStart afterName))
                            (lbl, r2) = case T.uncons (T.stripStart r1) of
                              Just ('{', _) -> fromRight ("", r1) (braced (T.stripStart r1))
                              _ -> ("", r1)
                            (txt, more) = go' (acc <> a) r2
                         in (txt, (d <> (if T.null lbl then "" else ", \"" <> lbl <> "\"")) : more)
                      _ -> go' (acc <> a <> "\\ar") (T.drop 3 b)
    arrowOf i j o = foldl' (\acc item -> acc >>= arrowItem (T.strip item)) (Right (Arrow i j 0 0 "" "{cm to}" [] [] [] [] False False 0 "" "" "" "" False)) (filter (not . T.null . T.strip) (topSplit ',' o))
    arrowItem item a
      | T.all (`elem` ("rlud" :: String)) item && not (T.null item) =
          Right a {aDRow = T.count "d" item - T.count "u" item, aDCol = T.count "r" item - T.count "l" item, aHasRelDir = True}
      | Just ('"', _) <- T.uncons item = do
          (lbl, after) <- quoted item
          let (swap, rest) = case T.uncons (T.stripStart after) of
                Just ('\'', more) -> (True, more)
                _ -> (False, after)
              opts = labelOpts (T.strip rest)
          Right a {aLabels = aLabels a <> [(lbl, ["swap" | swap] <> opts)]}
      | otherwise =
          let (k, v0) = T.breakOn "=" item
              key = T.strip k
              v = T.strip (T.drop 1 v0)
              hasV = not (T.null v0)
           in case key of
                "from" -> Right a {aFromName = unbrace v}
                "to" | hasV -> Right a {aToName = unbrace v}
                "rightarrow" -> Right a {aStart = "", aEnd = "{cm to}"}
                "to head" -> Right a {aEnd = "{cm to}"}
                "leftarrow" -> Right a {aStart = "{cm to}", aEnd = ""}
                "leftrightarrow" -> Right a {aStart = "{cm to}", aEnd = "{cm to}"}
                "hook" -> Right a {aStart = "{cm hook}"}
                "hook'" -> Right a {aStart = "{cm hook'}"}
                "hookrightarrow" -> Right a {aStart = "{cm hook}", aEnd = "{cm to}"}
                "hookleftarrow" -> Right a {aStart = "{cm to}", aEnd = "{cm hook'}"}
                "two heads" -> Right a {aEnd = "{cm to}{cm to}"}
                "twoheadrightarrow" -> Right a {aStart = "", aEnd = "{cm to}{cm to}"}
                "tail" -> Right a {aStart = "{cm to[reversed]}"}
                "rightarrowtail" -> Right a {aStart = "{cm to[reversed]}", aEnd = "{cm to}"}
                "maps to" -> Right a {aStart = "|"}
                "mapsto" -> Right a {aStart = "|", aEnd = "{cm to}"}
                "mapsfrom" -> Right a {aStart = "{cm to}", aEnd = "|"}
                "no head" -> Right a {aEnd = ""}
                "no tail" -> Right a {aStart = ""}
                "dash" -> Right a {aStart = "", aEnd = ""}
                "dashrightarrow" -> Right a {aStart = "", aEnd = "{cm to}", aPath = aPath a <> [dashed]}
                "dashleftarrow" -> Right a {aStart = "{cm to}", aEnd = "", aPath = aPath a <> [dashed]}
                "Rightarrow" -> Right a {aDouble = True, aStart = "", aEnd = "{Implies}"}
                "Leftarrow" -> Right a {aDouble = True, aStart = "{Implies}", aEnd = ""}
                "Leftrightarrow" -> Right a {aDouble = True, aStart = "{Implies}", aEnd = "{Implies}"}
                "Mapsto" -> Right a {aDouble = True, aStart = "|", aEnd = "{Implies}"}
                "equal" -> Right a {aDouble = True, aStart = "", aEnd = ""}
                "equals" -> Right a {aDouble = True, aStart = "", aEnd = ""}
                "dashed" -> Right a {aPath = aPath a <> [dashed]}
                "phantom" -> Right a {aPhantom = True}
                "crossing over" -> Right a {aPath = aPath a <> ["preaction={draw=white, line width=" <> pt (1.5 * ex) <> "}"]}
                "bend left" -> Right a {aTo = aTo a <> [item]}
                "bend right" -> Right a {aTo = aTo a <> [item]}
                "in" -> Right a {aTo = aTo a <> [item]}
                "out" -> Right a {aTo = aTo a <> [item]}
                "looseness" -> Right a {aTo = aTo a <> [item]}
                "shift left" -> (\x -> a {aShift = aShift a + x}) <$> shiftAmount hasV v
                "shift right" -> (\x -> a {aShift = aShift a - x}) <$> shiftAmount hasV v
                "start anchor" -> Right a {aStartAnchor = unbrace v}
                "end anchor" -> Right a {aEndAnchor = unbrace v}
                "description" -> Right a {aLabelAll = aLabelAll a <> descr}
                "swap" -> Right a {aLabelAll = aLabelAll a <> ["swap"]}
                "'" -> Right a {aLabelAll = aLabelAll a <> ["swap"]}
                "shorten" -> Right a {aPath = aPath a <> ["shorten <=" <> v, "shorten >=" <> v]}
                "labels" -> Right a {aLabelAll = aLabelAll a <> [unbrace v]}
                _
                  | key `elem` ["near start", "near end", "very near start", "very near end", "midway", "pos"] -> Right a {aLabelAll = aLabelAll a <> [item]}
                  | otherwise -> Right a {aPath = aPath a <> [item]}
    dashed = "dash pattern=on 2.8pt off 1.6pt"
    descr = ["anchor=center", "fill=white", "inner sep=" <> pt (0.5 * ex)]
    shiftAmount hasV v
      | not hasV = Right (0.56 * ex)
      | otherwise = case reads (T.unpack v) :: [(Double, String)] of
          [(x, "")] -> Right (x * 0.56 * ex)
          _ -> dimen v
    labelOpts t
      | T.null t = []
      | Just ('{', _) <- T.uncons t = either (const []) (\(inner, _) -> map T.strip (topSplit ',' inner)) (braced t)
      | otherwise =
          let ws = T.words t
           in [if w == "description" then T.intercalate ", " descr else w | w <- groupWords ws]
    groupWords ws = case ws of
      [] -> []
      w1 : w2 : w3 : more | T.unwords [w1, w2, w3] `elem` ["very near start", "very near end"] -> T.unwords [w1, w2, w3] : groupWords more
      w1 : w2 : more | T.unwords [w1, w2] `elem` ["near start", "near end"] -> T.unwords [w1, w2] : groupWords more
      w : more -> unbrace w : groupWords more
    quoted t = case T.uncons t of
      Just ('"', rest) ->
        let go' depth acc s = case T.uncons s of
              Nothing -> Left ("tikzcd の \" が閉じていません: " <> t)
              Just ('{', more) -> go' (depth + 1 :: Int) (T.snoc acc '{') more
              Just ('}', more) -> go' (depth - 1) (T.snoc acc '}') more
              Just ('"', more) | depth == 0 -> Right (acc, more)
              Just (c, more) -> go' depth (T.snoc acc c) more
         in go' 0 "" rest
      _ -> Left ("tikzcd のラベルを読めません: " <> t)
    hasName = any ("name=" `T.isPrefixOf`)
    isValidName n = case T.uncons n of
      Just (c, rest) ->
        (isAsciiUpper c || isAsciiLower c)
          && T.all (\x -> isAsciiUpper x || isAsciiLower x || isDigit x || x == '-' || x == '_') rest
          && not (T.all (`elem` ("rlud" :: String)) n)
      Nothing -> False
    collectNames = foldl' step (Right Set.empty)
      where
        step acc a = foldl' addLabel acc (aLabels a)
        addLabel acc (_, lopts) = foldl' addOpt acc lopts
        addOpt acc o
          | Just rawN <- T.stripPrefix "name=" o = do
              seen <- acc
              let n = T.strip rawN
              if not (isValidName n)
                then Left ("G08810: tikzcd のラベル名が不正です: " <> n)
                else
                  if Set.member n seen
                    then Left ("G08822" <> ": tikzcd のラベル名が重複しています: " <> n)
                    else Right (Set.insert n seen)
          | otherwise = acc
    validateArrow defined a = do
      let hasNamed = any (hasName . snd) (aLabels a)
          hasEndpoint = not (T.null (aFromName a)) || not (T.null (aToName a))
      when (hasEndpoint && (aHasRelDir a || hasNamed)) (Left ("G08812" <> ": from/to を指定した矢印に相対方向やラベルの name は併用できません"))
      let checkRef n
            | T.null n = pure ()
            | not (isValidName n) = Left ("G08810: tikzcd のラベル名が不正です: " <> n)
            | not (Set.member n defined) = Left ("G08817" <> ": tikzcd の未定義のラベルを参照しています: " <> n)
            | otherwise = pure ()
      checkRef (aFromName a)
      checkRef (aToName a)
    preNodeSource _ le a =
      let from = "tikzcd-" <> tshow (aRow a) <> "-" <> tshow (aCol a) <> anchorSuffix (aStartAnchor a)
          to = "tikzcd-" <> tshow (aRow a + aDRow a) <> "-" <> tshow (aCol a + aDCol a) <> anchorSuffix (aEndAnchor a)
          labelBase = if aPhantom a then ["anchor=center"] else ["auto", "inner sep=" <> pt (0.5 * ex)]
          node (lbl, lopts0) =
            let names = [n | o <- lopts0, Just n <- [T.stripPrefix "name=" o]]
                lopts = [o | o <- lopts0, not ("name=" `T.isPrefixOf` o)]
             in case names of
                  [] -> ""
                  nm : _ -> " node[" <> T.intercalate ", " (labelBase <> le <> aLabelAll a <> lopts) <> "] (" <> T.strip nm <> ") {" <> (if T.null (T.strip lbl) then "" else "$" <> (if aPhantom a then "" else "\\scriptstyle ") <> lbl <> "$") <> "}"
       in "\\path[draw=none" <> T.concat [", shift left=" <> pt (aShift a) | aShift a /= 0] <> "] (" <> from <> ") to[" <> T.intercalate ", " (aTo a) <> "]" <> T.concat (map node (aLabels a)) <> " (" <> to <> ");\n"
    arrowSource ae le a =
      let cellName n = if T.any (== '-') n && T.all (`elem` ("0123456789-" :: String)) n then "tikzcd-" <> n else n
          from = (if T.null (aFromName a) then "tikzcd-" <> tshow (aRow a) <> "-" <> tshow (aCol a) else cellName (aFromName a)) <> anchorSuffix (aStartAnchor a)
          to
            | not (T.null (aToName a)) = cellName (aToName a) <> anchorSuffix (aEndAnchor a)
            | T.null (aFromName a) || aDRow a /= 0 || aDCol a /= 0 = "tikzcd-" <> tshow (aRow a + aDRow a) <> "-" <> tshow (aCol a + aDCol a) <> anchorSuffix (aEndAnchor a)
            | otherwise = "tikzcd-" <> tshow (aRow a) <> "-" <> tshow (aCol a) <> anchorSuffix (aEndAnchor a)
          tips = aStart a <> "-" <> aEnd a
          pathOpts =
            ["draw" | not (aPhantom a)]
              <> ["line width=0.4pt", tips]
              <> ["double=white, double distance=" <> pt (0.2 * fs) | aDouble a]
              <> ["shift left=" <> pt (aShift a) | aShift a /= 0]
              <> ae
              <> aPath a
          labelBase = if aPhantom a then ["anchor=center"] else ["auto", "inner sep=" <> pt (0.5 * ex)]
          node (lbl, lopts0) =
            let lopts = [o | o <- lopts0, not ("name=" `T.isPrefixOf` o)]
             in " node[" <> T.intercalate ", " (labelBase <> le <> aLabelAll a <> lopts) <> "] {" <> (if T.null (T.strip lbl) then "" else "$" <> (if aPhantom a then "" else "\\scriptstyle ") <> lbl <> "$") <> "}"
       in "\\path[" <> T.intercalate ", " pathOpts <> "] (" <> from <> ") to[" <> T.intercalate ", " (aTo a) <> "]" <> T.concat (map node (aLabels a)) <> " (" <> to <> ");\n"
    anchorSuffix x = if T.null x then "" else "." <> x
    tshow :: Int -> Text
    tshow = T.pack . show
    splitRows b = filter (not . T.null . T.strip) (go' "" (T.unpack b) (0 :: Int))
      where
        go' acc s depth = case s of
          [] -> [T.pack (reverse acc)]
          '\\' : '\\' : more | depth == 0 -> T.pack (reverse acc) : go' "" more depth
          '{' : more -> go' ('{' : acc) more (depth + 1)
          '}' : more -> go' ('}' : acc) more (depth - 1)
          c : more -> go' (c : acc) more depth
    splitCells _ = topSplitAmp
    topSplitAmp row = go' "" (T.unpack row) (0 :: Int) False
      where
        go' acc s depth inQ = case s of
          [] -> [T.pack (reverse acc)]
          '"' : more -> go' ('"' : acc) more depth (not inQ)
          '&' : more | depth == 0 && not inQ -> T.pack (reverse acc) : go' "" more depth inQ
          c : more | c `elem` ("{[" :: String) -> go' (c : acc) more (depth + 1) inQ
          c : more | c `elem` ("}]" :: String) -> go' (c : acc) more (depth - 1) inQ
          c : more -> go' (c : acc) more depth inQ
    unbrace x0 =
      let x = T.strip x0
       in if "{" `T.isPrefixOf` x && "}" `T.isSuffixOf` x then T.strip (T.dropEnd 1 (T.drop 1 x)) else x
    dimen v =
      let (n, u) = T.span (\c -> not (isSpace c) && (c `elem` ("0123456789.-" :: String))) (T.strip v)
          k = case T.strip u of
            "pt" -> Just 1
            "mm" -> Just (72.27 / 25.4)
            "cm" -> Just (72.27 / 2.54)
            "em" -> Just fs
            "ex" -> Just ex
            "in" -> Just 72.27
            _ -> Nothing
       in case (reads (T.unpack n) :: [(Double, String)], k) of
            ([(x, "")], Just f) -> Right (x * f)
            _ -> Left ("tikzcd の長さを読めません: " <> v)
