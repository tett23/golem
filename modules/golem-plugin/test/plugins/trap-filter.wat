;; Provides the filter "crash", which traps in golem_invoke at the
;; instruction unreachable, the wasm function of index 4 (the imports are
;; none, so the index counts the functions of the module from 0), for the
;; message of the trap with the function and the offset (root ADR 0609).
(module
  (memory (export "memory") 1)
  ;; {"filters": ["crash"]}
  (data (i32.const 16) "\a1\67filters\81\65crash")
  (func (export "golem_abi_version") (result i32) (i32.const 9))
  (func (export "golem_alloc") (param i32) (result i32) (i32.const 4096))
  (func (export "golem_dealloc") (param i32 i32))
  (func (export "golem_describe") (result i64)
    (i64.or (i64.shl (i64.const 16) (i64.const 32)) (i64.const 16)))
  (func (export "golem_invoke") (param i32 i32) (result i64)
    unreachable))
