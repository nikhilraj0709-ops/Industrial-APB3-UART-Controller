# Vivado IP packages

| Package | Status |
|---|---|
| `corrected_gapless/uart_apb3_controller` | Corrected eight-source copy, catalog recognized as `user.org:peripheral:uart_apb3_controller:1.1`; independent output-product generation and integration not established |
| `release_20261130_094324/uart_apb3_controller` | Historical v1.0; seven of eight sources match current RTL, TX is the original revision |

For the corrected board build use the active `rtl/` sources and [portable build flow](../docs/Reproduction_Guide.md). Add only the corrected repository path to Vivado's IP repository settings if evaluating v1.1; check the catalog and validate in your own integration before relying on it. The packaging Tcl is an experimental record, not a qualified one-click release flow. [Catalog screenshot](../media/ip_catalog_recognition.png) · [Corrected source integrity](../results/release_audit/Corrected_IP_Source_Integrity.csv) · [Historical audit](../results/release_audit/Packaged_IP_Audit.csv).
