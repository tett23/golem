;; Declares the delimiters $ and $$ of formulas (root ADR 0785) and nothing
;; else. Every call of golem_invoke traps: reading the delimiters calls none.
(module
  (memory (export "memory") 1)
  ;; {"math-delimiters": ["$", "$$"]}
  (data (i32.const 16) "\a1\6fmath-delimiters\82\61$\62$$")
  (func (export "golem_abi_version") (result i32) (i32.const 9))
  (func (export "golem_alloc") (param i32) (result i32) (i32.const 4096))
  (func (export "golem_dealloc") (param i32 i32))
  (func (export "golem_describe") (result i64)
    (i64.or (i64.shl (i64.const 16) (i64.const 32)) (i64.const 23)))
  (func (export "golem_invoke") (param i32 i32) (result i64)
    unreachable))
