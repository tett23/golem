module Main (main) where
import Control.Exception (evaluate)
import Control.Monad
import Data.Map.Strict qualified as Map
import Data.Maybe
import Data.Set qualified as Set
import Gen
import Golem.Layout.Look (NoteId (..))
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Types
import System.Timeout (timeout)
main :: IO ()
main = forM_ [(c, r, n, l) | c <- [20], r <- [3], n <- [15 .. 17], l <- [3 .. 6]] $ \(c, r, n, l) -> do
  let sp = spanAt 1
      ls = [LineBox i [NoteBody (NoteId sp 0) n | i == 1] [] [] 0 | i <- [1 .. l]]
  ok <- isJust <$> timeout 1000000 (evaluate (length (show (paginateHardPrefixes (PageBreaking 1 1) (Map.singleton 1 (r, sp)) (\_ _ _ _ -> []) Set.empty c 1 (ColumnSet 1 100 10 0) c [FParagraph defaultKeep ls]))))
  putStrLn ("capacity " <> show c <> " hard " <> show r <> " note lines " <> show n <> " paragraph lines " <> show l <> ": " <> (if ok then "ends" else "does not end in 1 s"))
