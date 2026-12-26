export class ApiError extends Error {
  constructor(message, issues) {
    super(message);
    // What's wrong with each field, for content that can't be saved.
    this.issues = issues;
  }
}

async function request(method, path, body) {
  const response = await fetch(`/api/${path}`, {
    method,
    headers: body === undefined ? {} : { "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const result = await response.json();
  if (!response.ok) throw new ApiError(result.error ?? `error ${response.status}`, result.issues);
  return result;
}

export const get = (path) => request("GET", path);
export const post = (path, body) => request("POST", path, body);
export const put = (path, body) => request("PUT", path, body);
export const remove = (path) => request("DELETE", path);
