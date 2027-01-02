-- | Whether a build takes what the build before it left (root ADR 0896).
module Golem.Syntax.Reuse
  ( Reuse (..),
    stateBefore,
    stateAfter,
  )
where

{- | What a build starts from. One 'FromScratch' makes no state for the next
either; one of a process that stays, 'Resident', takes the state before it,
when there is one, and gives its own.
-}
data Reuse state = FromScratch | Resident !(Maybe state)
  deriving stock (Functor)

-- | The state that a build takes.
stateBefore :: Reuse state -> Maybe state
stateBefore = \case
  FromScratch -> Nothing
  Resident before -> before

-- | The state that a build leaves, made only for a process that stays.
stateAfter :: Reuse before -> after -> Maybe after
stateAfter reuse after = case reuse of
  FromScratch -> Nothing
  Resident _ -> Just after
