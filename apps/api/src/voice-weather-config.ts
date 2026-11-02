export const weatherInstructions =
  "Use get_weather when the caller asks about weather or wants to check outdoor job conditions. Ask for the job address or Eircode, date and local time if missing; clarify ambiguous dates and times rather than guessing. Use the current date supplied by the server to interpret relative dates and confirm the intended day and time with the caller. Times must include a UTC offset and an IANA time zone; use Europe/Dublin only for an Irish job. Never infer customer identity from an address or name. The lookup is read-only and does not schedule or change a job. Report the actual returned forecast period, resolved location, conditions and source MET Norway. Forecasts are estimates, never guarantees of safe working conditions. Only state a percentage if precipitationChance is supplied; if it is zero but hasPrecipitationChance is true, say less than one percent, never zero; a missing percentage is unknown, not zero. Do not infer a rain probability from a weather icon, cloud cover or precipitation amount. If unavailable, past, ambiguous or outside the forecast range, say so; never substitute today's weather for the requested date. Never automatically reschedule work. When the caller supplies an intended job time, include scheduledAt and timeZone in prepare_job for their explicit review, or scheduledAt null when not given. This is an internal plan, not a customer booking or commitment. ";
export const weatherTool = {
  type: "function" as const,
  name: "get_weather",
  description:
    "Check the forecast for a customer's job address, date and time. Read-only; ask for missing or ambiguous details. May return a 1, 6 or 12-hour forecast period, rather than an exact-hour forecast. Weather beyond the available range is unavailable, not a prediction. Never invent probabilities or change job dates.",
  strict: true,
  parameters: {
    type: "object",
    additionalProperties: false,
    properties: {
      customer: { type: "string", minLength: 1, maxLength: 160 },
      address: { type: "string", minLength: 1, maxLength: 500 },
      dateTime: {
        type: "string",
        minLength: 20,
        maxLength: 80,
        description:
          "Confirmed ISO 8601 date and time with UTC offset, e.g. 2026-11-05T09:00:00+00:00",
      },
      timeZone: {
        type: "string",
        minLength: 1,
        maxLength: 80,
        description: "Confirmed IANA time zone, e.g. Europe/Dublin",
      },
    },
    required: ["customer", "address", "dateTime", "timeZone"],
  },
};
