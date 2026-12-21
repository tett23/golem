{- | Tests for root ADR 0761 (I4): a 'KindMath' box carrying 'bcMath' with
the mark as 'bcText' preserves its Latin class ('A') and 'lkNoBreak' range behavior.
-}
module MathBoxSpec (mathBoxTests) where

import Data.Ratio ((%))
import Fixtures (fs, sp)
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (Look (..))
import Test.Tasty
import Test.Tasty.HUnit

mathBoxTests :: TestTree
mathBoxTests =
  testGroup
    "typed KindMath boxes with the mark as bcText (root ADR 0761)"
    [ testCase "root ADR 0761 I4: KindMath box with the mark as bcText preserves class and noBreak" $ do
        let mb = MathBoxPiece 0 (IR.MathAtom "x")
            envBase =
              (defaultComposeEnv fs)
                { ceMathPieces = \_ _ _ -> [(mb, 1 % 2, (1 % 4, 1 % 8, 1 % 12), 0)],
                  ceRestyle = \lk -> \case
                    IR.CharStyle _ "no-break" _ -> lk {lkNoBreak = True}
                    _ -> lk
                }
            mathInl = IR.MathInline sp "" (IR.MathAtom "x")
            -- Plain composition populates bcMath with the mark as bcText and the KindMath tag
            plainItems = fst (composeInlines envBase [mathInl])
            mathBoxes = [c | Box _ c <- plainItems, boxKind c == KindMath]
        length mathBoxes @?= 1
        case mathBoxes of
          [c] -> do
            bcText c @?= mathBoxMark
            bcMath c @?= Just mb
          _ -> assertFailure "expected one KindMath box"

        -- Inside a no-break range, breakable glue adjacent to a KindMath box is held
        let nbItems = fst (composeInlines envBase [IR.CharStyle sp "no-break" [mathInl, IR.Text sp "a"]])
            hasHeldGlueBeforeGlue = any (\case (Penalty _ p NoHyphen, Glue {}) -> p >= infPenalty; _ -> False) (zip nbItems (drop 1 nbItems))
        assertBool ("expected held penalty before glue inside no-break range: " <> show nbItems) hasHeldGlueBeforeGlue

        -- Japanese character followed by KindMath receives Western-adjacent class ('A') spacing
        let jaMath = fst (composeInlines envBase [IR.Text sp "あ", mathInl])
            jaOnly = fst (composeInlines envBase [IR.Text sp "あ", IR.Text sp "A"])
            gluesOf xs = [(itemWidth g, itemStretch g, itemShrink g) | g@Glue {} <- xs]
        gluesOf jaMath @?= take (length (gluesOf jaMath)) (gluesOf jaOnly)
    ]
