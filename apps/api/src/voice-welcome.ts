/** A server-owned opening, tied to the original call start rather than a retry's clock. */
export function voiceWelcome(startedAt: number) {
  const hour = Number(
    new Intl.DateTimeFormat("en-IE", {
      timeZone: "Europe/Dublin",
      hour: "numeric",
      hourCycle: "h23",
    }).format(new Date(startedAt)),
  );
  const period = hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening";
  const greeting =
    hour >= 5 && hour < 23
      ? `Hey, how's your ${period} going?`
      : "Hey, how are you getting on?";
  return `At the start of this call, welcome the caller once in warm, natural English: "${greeting}" Then pause and listen. Keep it short and familiar, without an assistant introduction, list of features or question about jobs. If you have already greeted them, do not greet again. If the caller speaks first, listen and respond to what they said instead of interrupting with a greeting. Never restart the welcome later in the call.`;
}
