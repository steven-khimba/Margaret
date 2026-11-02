# Subtle shared weather background

The job content leads. The sky is a pale wash, with one small Meteocons mark and sparse rain strokes. Neighbouring periods blend across their real time boundaries, with a slight cloud-shaped curve. A narrow rain interval keeps its own centre and always retains the small wet symbol. Unknown time stays neutral.

The composition now lives in the authenticated API, which accepts bounded forecast data and returns a standard PNG. It accepts no HTML, SVG or arbitrary image URLs. Trusted Meteocons SVGs are converted to bundled pixel assets at build time. No browser engine, graphics service, font or platform-specific layout is required in production. iOS validates and displays the image. Web and Android can use that same contract; their workspace screens have not yet been connected. The browser artifact here is a decoding and composition preview.

Actual simulator images were reviewed in light, dark and accessibility text, including job list, detail, sheets, disabled and error states. The job title remains the strongest element. Compared with the earlier version, the large suns and rectangular weather bands have been removed. The bright/dark backgrounds and a brief rain chance remain distinguishable.

The full repository gate passed 174 tests and 65 guard assertions. All 11 browser journeys, 20 native logic tests and 12 visual groups passed. Cloudflare-generated PNG pixels match the local renderer. Two visual groups also passed offline with the fixture server stopped. A Worker dry run passed; nothing was deployed. See verification.json for receipts and evidence boundaries.
