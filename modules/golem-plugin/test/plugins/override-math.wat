;; Provides the inline command and the block command "math", neither of
;; which a plugin may override (root ADR 0784). Never invoked.
(module
  (memory (export "memory") 1)
  ;; {"blocks": ["math"], "commands": ["math"]}
  (data (i32.const 16) "\a2\66blocks\81\64math\68commands\81\64math")
  (func (export "golem_abi_version") (result i32) (i32.const 9))
  (func (export "golem_alloc") (param i32) (result i32) (i32.const 4096))
  (func (export "golem_dealloc") (param i32 i32))
  (func (export "golem_describe") (result i64)
    (i64.or (i64.shl (i64.const 16) (i64.const 32)) (i64.const 29)))
  (func (export "golem_invoke") (param i32 i32) (result i64) (i64.const 0)))
