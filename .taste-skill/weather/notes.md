# Weather direction

The screen answers: what conditions are forecast when this job is planned?

Keep the existing Margaret native design. The dealt desktop frame conflicts with the repository's native page/header/field/section/bottom-action rules; those repository instructions take precedence. Reuse the neutral system type and MargaretTheme surfaces, with SF Symbols for forecast conditions. Keep weather subordinate to the job and planned time, rather than a dashboard or coloured weather card.

Objects: selected business, customer, job, full site address/Eircode, optional planned instant and IANA time zone, forecast grid coordinates, provider period, temperature in °C, wind in km/h, precipitation chance only when supplied, forecast update time. Customer identity and job version remain server bound. Public grid data may be cached without customer labels; each native result is keyed to the job/customer/context/address/time/zone snapshot.

One compact icon beside a scheduled job; the notebook shows conditions, provider period and source. Missing date or address does not imply a forecast. Out-of-range dates, lookup failure, unknown probability and past times are explicit. Planned dates remain internal until the contractor makes a separate customer commitment.
