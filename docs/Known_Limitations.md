# Qualification and known limitations

- The project is an industrial-oriented prototype, not commercial or safety-certified IP.
- Corrected physical testing at 115200 8N1 passed 512 and 4096 bytes, but the 32768-byte burst lost 19 bytes. The root cause is unresolved. No full corrected hardware matrix or sustained lossless guarantee is established.
- Original 6144-byte matrix and historical module waveforms must not be attributed to the corrected TX revision.
- Merged native code coverage failed; no aggregate 100% coverage claim. FIFO and other selected functional bins are scoped to their test. Formal harnesses are present; completed formal proofs and final corrected gate-level sign-off are not established.
- Post-route timing passed the applied constraints. The reports include 36 TIMING-18 methodology warnings, 7 missing input delays and 27 missing output delays; external CDC/timing sign-off is incomplete. Estimated 77 mW power is vectorless and low confidence.
- Portable smoke and nine functional runs were executed. Full portable UVM, FPGA build and programming wrappers remain unqualified end-to-end. Exact bitstream reproduction is not guaranteed.
- Corrected IP v1.1 was recognized in the Vivado catalog, but independent output-product generation and integration are not established.
- Only recorded WDB signals can be inspected. The old FIFO WDB has limited visibility; use the recovered supplement. Corrected standalone gapless TX signal history is not established, and no dedicated corrected TX screenshot is claimed.
- Raw historical logs include failed attempts, absolute paths and potentially machine-specific metadata. Publication requires a privacy and third-party redistribution audit. No reuse license has been selected.
