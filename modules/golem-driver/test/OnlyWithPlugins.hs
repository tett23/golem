{-# LANGUAGE CPP #-}

-- | The tests that need the plugins, for the modules whose string gaps CPP would break.
module OnlyWithPlugins (onlyWithPlugins) where

{- | The items, or none in a build without the plugins (cabal.project.wasm,
wasm32), where any project with [plugins] is G06106 (docs/adr/0199).
-}
onlyWithPlugins :: [a] -> [a]
#ifdef GOLEM_PLUGINS
onlyWithPlugins = id
#else
onlyWithPlugins = const []
#endif
