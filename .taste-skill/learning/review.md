# Learning interface review

The existing Margaret app direction was retained; these are working screens added to its current design system. No direction redraw, new font, illustration or invented product metric was introduced.

The screen's question is: what does Margaret remember for this business, customer or job? The customer selector and persistent name, location/contact and record suffix establish scope before any memory or conversation. The same-name customers in the captures are isolated test fixtures.

## Browser

Chrome journeys exercise real authenticated APIs, customer separation, manual memory creation, correction and forgetting at 1440, 768 and 390 pixels. The production build was also opened with a local fixture backend and reviewed in light and dark appearance. `built/` contains those viewport captures.

The independent taste inspector measured a script-free copy of the authenticated production DOM, not an unauthenticated login screen. Its report and screenshots are in `inspect-approved/`. Dynamic select state was explicitly serialised into this copy. It reports zero failures and one warning: a 40px separation inside the memory panel. This gap separates settings from the memory list rather than stretching a card to match a neighbour. The `button-fx` allowance covers the existing app chrome; new learning controls use flat buttons.

The frame has equal margins, wraps identifying details on the phone and uses real status and allowance counts. The seven app critique questions pass for hierarchy, edges, restrained semantic colour, consistent counts, honest empty states, no unnecessary charts and folded mobile navigation. The long memory/history page remains scrollable rather than compressing records into small type.

## Native

Simulator-host visual tests render memory, conversation/draft, call-context and customer-link screens in light/dark and regular/maximum accessibility text. Wrapping menu labels replaced clipped system picker labels. See `delivery/`.

Authenticated UI journeys additionally cover the empty state, disabled action, memory keyboard, confirmed memory, correction sheet, conversation keyboard and provider-unavailable feedback. Shared keyboard dismissal and distinct correction-sheet accessibility labels were verified. Final successful captures are in `delivery/`; intermediate folders preserve earlier local review evidence.

Source, simulator and local provider fixtures do not establish physical-device audio, actual provider transcript coverage or production acceptance. Automatic learning stays off pending the provider evaluation described in `docs/self-learning.md`.
