# More visible job weather and device caching

Keep the existing native notebook layout, system type and theme roles. The supplied phone screenshot showed the rain cloud blending into the card and rain marks that required close inspection. Increase the colour difference between clear sky, cloud and rain while preserving soft timeline transitions; raise the Meteocons opacity so the cloud has a visible silhouette. No extra weather section or on-card explanation.

Clear light sky is blue, wet light sky is blue-grey; both remain pale enough for native labels. Dark weather uses distinct navy and slate surfaces. Rain marks and the Meteocons cue are stronger, including a short rainy interval in an otherwise clear job. The job title remains the strongest text.

Forecast and PNG caches last 30 minutes from receipt, survive reopening and remain scoped to the exact account, business and job context. The jobs-list refresh and screen/background lifecycle retain completed cache entries. Repeated/incomplete forecasts no longer cause immediate requests. Concurrent artwork requests share a download; cancelled work cannot populate a later workspace.

The fixture regeneration script in this directory reconstructs every existing Swift fixture query and verifies its SHA-256 filename before replacing the PNG. All 34 fixture queries matched. The native visual matrix uses those server-produced images. Final screenshot review and verification results follow after the local suite finishes.

Final review: 173 local native tests and the final 40 weather tests passed. Reviewed actual simulator screenshots from `/tmp/margaret-build17-weather-final.xcresult`, with 144 attachments covering light/dark, standard/accessibility text, unknown/partial forecasts, list/detail and schedule sheets/errors. Clearer cloud/rain and blue skies remain readable against job text. Preserved the existing curved time blend. Source 774a535 archived and signed locally for build 17.
