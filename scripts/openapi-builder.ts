export function createOpenAPIPaths() {
  const paths: Record<
    string,
    Record<string, { parameters?: unknown[]; [key: string]: unknown }>
  > = {};
  function route(
    path: string,
    method: string,
    summary: string,
    body?: unknown,
    bodyRequired = true,
  ) {
    paths[path] ??= {};
    paths[path][method] = {
      summary,
      security: [{ bearerAuth: [] }],
      ...(path.includes("{id}")
        ? {
            parameters: [
              {
                name: "id",
                in: "path",
                required: true,
                schema: { type: "string" },
              },
            ],
          }
        : {}),
      ...(body
        ? {
            requestBody: {
              required: bodyRequired,
              content: { "application/json": { schema: body } },
            },
          }
        : {}),
      responses: {
        "200": { description: "Successful operation" },
        "400": { description: "Validation failed" },
        "401": { description: "Authentication required" },
        "403": { description: "Insufficient permission" },
        "409": { description: "Stale version or conflicting operation" },
        "503": { description: "Provider or configuration unavailable" },
      },
    };
  }
  return { paths, route };
}
