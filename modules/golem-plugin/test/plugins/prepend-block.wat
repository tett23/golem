;; A template: the filter "prepend" returns the document of the file
;; {{FILE}} with one block put first, the CBOR of which the test fills in
;; for {{BLOCK}} ({{BLOCK_LEN}} bytes), for the positions of the nodes a
;; plugin makes (root ADR 0609); the documents of the other files it
;; returns as they came, as the block stands at the top of its file. The request is as in identity.wat; the
;; document is [abi, file, [* block]] with an abi and a file below 24 and
;; fewer than 23 blocks, so its array of blocks starts at its fourth byte
;; with one byte of length.
(module
  (memory (export "memory") 2)
  (global $heap (mut i32) (i32.const 65536))
  ;; {"filters": ["prepend"]}
  (data (i32.const 16) "\a1\67filters\81\67prepend")
  (data (i32.const 256) "{{BLOCK}}")
  (func (export "golem_abi_version") (result i32) (i32.const {{ABI}}))
  (func (export "golem_alloc") (param $n i32) (result i32) (local $p i32)
    (local.set $p (global.get $heap))
    (global.set $heap (i32.add (global.get $heap) (local.get $n)))
    (local.get $p))
  (func (export "golem_dealloc") (param i32 i32))
  (func (export "golem_describe") (result i64)
    (i64.or (i64.shl (i64.const 16) (i64.const 32)) (i64.const 18)))
  (func (export "golem_invoke") (param $ptr i32) (param $len i32) (result i64)
    (local $skip i32) (local $doc i32) (local $at i32)
    (local.set $skip (i32.add (i32.const 3)
      (i32.and (i32.load8_u (i32.add (local.get $ptr) (i32.const 2))) (i32.const 31))))
    (local.set $at (i32.add (local.get $ptr) (local.get $skip)))
    (local.set $doc (i32.sub (i32.sub (local.get $len) (local.get $skip)) (i32.const 2)))
    ;; response = [document, []] at 1024
    (i32.store8 (i32.const 1024) (i32.const 0x82))
    ;; a document of another file, as it came
    (if (i32.ne (i32.load8_u (i32.add (local.get $at) (i32.const 2))) (i32.const {{FILE}}))
      (then
        (memory.copy (i32.const 1025) (local.get $at) (local.get $doc))
        (i32.store8 (i32.add (i32.const 1025) (local.get $doc)) (i32.const 0x80))
        (return (i64.or (i64.shl (i64.const 1024) (i64.const 32))
          (i64.extend_i32_u (i32.add (local.get $doc) (i32.const 2)))))))
    ;; the head of the document: the array of three, the abi, the file
    (memory.copy (i32.const 1025) (local.get $at) (i32.const 3))
    ;; the array of blocks, one longer
    (i32.store8 (i32.const 1028) (i32.add (i32.load8_u (i32.add (local.get $at) (i32.const 3))) (i32.const 1)))
    (memory.copy (i32.const 1029) (i32.const 256) (i32.const {{BLOCK_LEN}}))
    (memory.copy (i32.add (i32.const 1029) (i32.const {{BLOCK_LEN}}))
      (i32.add (local.get $at) (i32.const 4)) (i32.sub (local.get $doc) (i32.const 4)))
    (i32.store8 (i32.add (i32.const 1025) (i32.add (local.get $doc) (i32.const {{BLOCK_LEN}}))) (i32.const 0x80))
    (i64.or (i64.shl (i64.const 1024) (i64.const 32))
      (i64.extend_i32_u (i32.add (local.get $doc) (i32.const {{BLOCK_LEN_PLUS_2}}))))))
