{-# LANGUAGE RankNTypes #-}

{- | The stages of the evaluation of a project (root ADR 0801), for the
detailed timings of golem build. This package knows neither the clock nor
the report: the caller says what to do around a stage.
-}
module Golem.Evaluate.Stages
  ( EvaluateStage (..),
    StageObserver (..),
    observeStage,
  )
where

import Golem.Doc.Count (IrCount)

data EvaluateStage
  = -- | the sources and the settings, read and parsed
    StageLoad
  | -- | the functions of .emet and the plugins
    StageExtensions
  | -- | the images, the tables and the bibliography
    StageAssets
  | -- | the static checks before S0
    StageStatic
  | StageS0
  | -- | the filters of the book and S1
    StageS1
  deriving stock (Eq, Show)

{- | Runs a stage. The first function given evaluates the result of the stage
as far as it can be, and an observer runs it before the stage ends; the
second counts the values the stage went through (root ADR 0831).
-}
newtype StageObserver = StageObserver {runStage :: forall a. EvaluateStage -> (a -> ()) -> (a -> [IrCount]) -> IO a -> IO a}

-- | A stage, or its action alone when there is no observer: nothing more is evaluated then.
observeStage :: Maybe StageObserver -> EvaluateStage -> (a -> ()) -> (a -> [IrCount]) -> IO a -> IO a
observeStage observer stage force counts act = case observer of
  Nothing -> act
  Just obs -> runStage obs stage force counts act
