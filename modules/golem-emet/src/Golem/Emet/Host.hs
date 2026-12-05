{-# LANGUAGE GADTs #-}

{- | The two driver entry points and the operations bundled Emet commands
can ask for (root ADR 0570). The state and the source sites belong to the
driver. A command only sees opaque references to the data for its call.
-}
module Golem.Emet.Host
  ( BundledAction (..),
    BundledPhase (..),
    BundledHandler (..),
    HostRequest (..),
    HostEffect (..),
    effectName,
    ImportLookup (..),
    TableRead (..),
    TableMaterial (..),
    HostReference (..),
  )
where

import Data.Int (Int64)
import Data.Text (Text)
import Golem.Doc.IR (Block, Inline, Table)
import Golem.Syntax (Diagnostic)

data BundledAction
  = CollectImport
  | BindImport
  | BuildTable
  | BuildContents
  | SetVariable
  | BuildBody
  | BuildFrameValue
  | BuildPrintings
  | DefineNote
  | ReferenceNote
  deriving stock (Eq, Show)

data BundledPhase = CollectDependencies | EvaluateManuscript
  deriving stock (Eq, Show)

data ImportLookup = ImportFound | ImportMissing | ImportUnreadable
  deriving stock (Eq, Show)

data TableRead = TableReady ![Table] | TableNotFound | TableRejected

-- | The index of a driver table in this invocation's carried IR.
newtype TableMaterial = TableMaterial Int

{- | These values are minted by the bundled evaluator and never decoded
from an Emet constructor or a manuscript string.
-}
data HostReference
  = ImportSiteReference
  | ImportExportsReference !ImportLookup
  | TableSourceReference
  | TableMaterialReference !TableMaterial
  | DiagnosticReference !Diagnostic
  | VariableReference
  | BodyReference
  | FrameReference
  | PrintingReference
  | NoteReference

data HostRequest a where
  DeclareImport :: HostRequest ()
  LookupImportExports :: HostRequest ImportLookup
  BindImportExports :: !ImportLookup -> HostRequest ()
  ReadTable :: HostRequest TableRead
  ReportDiagnostic :: !Diagnostic -> HostRequest ()
  BindVariableValue :: !Int64 -> HostRequest Int64
  EvaluateBodyContents :: !Int64 -> !(Maybe Text) -> HostRequest ([Block], Int64)
  LookupFrameValue :: HostRequest (Maybe (Text, [Block]))
  ReadPrintingContext :: HostRequest [[Inline]]
  LookupPrintingStyle :: HostRequest (Maybe [[Inline]])
  RegisterNamedNote :: !Int64 -> HostRequest Int64
  ReferenceNamedNote :: HostRequest [Inline]

newtype BundledHandler state = BundledHandler
  { runHostRequest :: forall a. HostRequest a -> state -> (Either Diagnostic a, state, [Diagnostic])
  }

{- | The requests of a bundled signature. Individual commands bring in
the operations they use as their driver adapters are migrated.
-}
data HostEffect
  = ImportDeclarationEffect
  | ImportBindingEffect
  | BindingsEffect
  | BodyEffect
  | ContextEffect
  | AssetEffect
  | NotesEffect
  | DiagnosticsEffect
  deriving stock (Eq, Ord, Show, Enum, Bounded)

effectName :: HostEffect -> Text
effectName = \case
  ImportDeclarationEffect -> "importDeclaration"
  ImportBindingEffect -> "importBinding"
  BindingsEffect -> "bindings"
  BodyEffect -> "body"
  ContextEffect -> "context"
  AssetEffect -> "asset"
  NotesEffect -> "notes"
  DiagnosticsEffect -> "diagnostics"
