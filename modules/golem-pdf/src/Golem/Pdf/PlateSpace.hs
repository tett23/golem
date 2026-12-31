{- | The colour spaces of the plates and the graphics states of overprint
(root ADR 0660), with references of any kind: the writer makes them for the
pages, and the single colour of an imported figure for its own objects (root
ADR 0837). One plate has one definition in a PDF.
-}
module Golem.Pdf.PlateSpace
  ( separationSpace,
    deviceNSpace,
    tintCalculator,
    overprintState,
  )
where

import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf.Object
import Golem.Pdf.Swatch
import Golem.Syntax.Text (tshow)

-- | The Separation of a plate.
separationSpace :: SpotInk -> ObjOf ref
separationSpace (SpotInk name (c, m, y, k)) =
  OArr
    [ OName "Separation",
      OName (colorantName name),
      OName "DeviceCMYK",
      ODict
        [ ("FunctionType", OInt 2),
          ("Domain", OArr [OInt 0, OInt 1]),
          ("C0", OArr (replicate 4 (OInt 0))),
          ("C1", OArr (map (OReal . componentRatio) [c, m, y, k])),
          ("N", OInt 1)
        ]
    ]

-- | The DeviceN of plates: where the Separation of each is, and their 'tintCalculator'.
deviceNSpace :: (SpotInk -> ObjOf ref) -> ObjOf ref -> [SpotInk] -> ObjOf ref
deviceNSpace separationOf function inks =
  OArr
    [ OName "DeviceN",
      OArr [OName (colorantName name) | SpotInk name _ <- inks],
      OName "DeviceCMYK",
      function,
      ODict
        ( ("Colorants", ODict [(colorantName name, separationOf ink) | ink@(SpotInk name _) <- inks, not (isProcessInk ink)])
            : [("Process", ODict [("ColorSpace", OName "DeviceCMYK"), ("Components", OArr [OName name | SpotInk name _ <- processInks])]) | any isProcessInk inks]
        )
    ]

-- | The function of a DeviceN: the sum of the alternate colours by their tints, 1 at the most.
tintCalculator :: [SpotInk] -> ObjOf ref
tintCalculator inks =
  OStream
    [ ("FunctionType", OInt 4),
      ("Domain", bounds (length inks)),
      ("Range", bounds 4)
    ]
    (TE.encodeUtf8 ("{ " <> T.intercalate " " outputs <> " " <> tshow (n + 4) <> " 4 roll" <> T.replicate n " pop" <> " }"))
  where
    n = length inks
    bounds count = OArr (concat (replicate count [OInt 0, OInt 1]))
    outputs = zipWith output [0 ..] [\(c, _, _, _) -> c, \(_, m, _, _) -> m, \(_, _, y, _) -> y, \(_, _, _, k) -> k]
    output j f =
      "0"
        <> T.concat [" " <> tshow (n - i + j) <> " index " <> componentRatio (f cmyk) <> " mul add" | (i, SpotInk _ cmyk) <- zip [0 ..] inks]
        <> " dup 1 gt { pop 1 } if"

overprintState :: Overprint -> ObjOf ref
overprintState (Overprint stroke fill mode) =
  ODict [("Type", OName "ExtGState"), ("OP", OBool stroke), ("op", OBool fill), ("OPM", OInt (toInteger mode))]
