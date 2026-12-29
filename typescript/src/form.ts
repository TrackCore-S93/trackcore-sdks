/**
 * A multipart form with one file in it, as a request body.
 *
 * Where the runtime can hold the file as a `Blob`, the form is a `FormData`
 * and `fetch` writes it: Node, Bun, Deno, a browser. React Native cannot make
 * a `Blob` from bytes (`new Blob([arrayBuffer])` throws there), so a photo or
 * a recording handed over as `{ bytes }` could not be put in a `FormData` at
 * all. For that one case the form is written here, byte for byte, and sent
 * as the body with its own `Content-Type`. A body of bytes is something
 * every runtime's `fetch` sends.
 */

/** The file in the form. */
export interface FormFile {
  /** The form field: `image`, `audio`. */
  readonly field: string;
  readonly file: Blob | { readonly bytes: Uint8Array };
  /** What the file is, for a file given as bytes. */
  readonly contentType: string;
  /** Already free of quotes and line breaks. */
  readonly filename: string;
}

/** What to hand `transport.request`: the body, and its content type when this file wrote the form. */
export interface SentForm {
  readonly rawBody: BodyInit;
  readonly headers?: Readonly<Record<string, string>>;
}

/** The form: the file first, then each text field in order. */
export function fileForm(file: FormFile, text: ReadonlyArray<readonly [string, string]> = []): SentForm {
  const blob = file.file instanceof Blob ? file.file : blobOf(file.file.bytes, file.contentType);
  if (blob !== null) {
    const form = new FormData();
    form.append(file.field, blob, file.filename);
    for (const [name, value] of text) form.append(name, value);
    return { rawBody: form };
  }
  return written(file.field, (file.file as { bytes: Uint8Array }).bytes, file.contentType, file.filename, text);
}

/** The bytes as a Blob, or `null` where the runtime cannot make one from bytes. */
function blobOf(bytes: Uint8Array, type: string): Blob | null {
  // Copy the view into a fresh ArrayBuffer. A Uint8Array over a shared
  // buffer is not a BlobPart in the DOM types, and the copy is the file.
  const copy = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
  try {
    return new Blob([copy as ArrayBuffer], { type });
  } catch {
    return null;
  }
}

function written(
  field: string,
  bytes: Uint8Array,
  contentType: string,
  filename: string,
  text: ReadonlyArray<readonly [string, string]>,
): SentForm {
  const boundary = `trackcore-form-${token()}${token()}`;
  const chunks: Uint8Array[] = [
    utf8(
      `--${boundary}\r\n` +
        `Content-Disposition: form-data; name="${quoted(field)}"; filename="${quoted(filename)}"\r\n` +
        `Content-Type: ${contentType.replace(/[\r\n]/g, "")}\r\n\r\n`,
    ),
    bytes,
  ];
  for (const [name, value] of text) {
    chunks.push(utf8(`\r\n--${boundary}\r\nContent-Disposition: form-data; name="${quoted(name)}"\r\n\r\n`), utf8(value));
  }
  chunks.push(utf8(`\r\n--${boundary}--\r\n`));

  const body = new Uint8Array(chunks.reduce((total, chunk) => total + chunk.byteLength, 0));
  let at = 0;
  for (const chunk of chunks) {
    body.set(chunk, at);
    at += chunk.byteLength;
  }
  return { rawBody: body, headers: { "Content-Type": `multipart/form-data; boundary=${boundary}` } };
}

/** A header value cannot carry a quote or a line break. */
function quoted(value: string): string {
  return value.replace(/[\r\n"]/g, "");
}

function token(): string {
  return Math.floor(Math.random() * 0xffffffff).toString(16).padStart(8, "0");
}

/**
 * UTF-8, written out. `TextEncoder` is not in every React Native this SDK
 * supports, and this path exists for React Native.
 */
function utf8(text: string): Uint8Array {
  const out: number[] = [];
  for (const character of text) {
    const code = character.codePointAt(0) as number;
    if (code < 0x80) out.push(code);
    else if (code < 0x800) out.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    else if (code < 0x10000) out.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    else out.push(0xf0 | (code >> 18), 0x80 | ((code >> 12) & 0x3f), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
  }
  return Uint8Array.from(out);
}
