module Main (main) where

main :: IO ()
main = defaultMainReportingSkips (const tests)
