import { useId, useState, type ChangeEvent } from "react";
import { api } from "../api";
import { useAttachments } from "../queries";

const MAX_BYTES = 5 * 1024 * 1024;
const TYPES = "image/png,image/jpeg,image/gif,image/webp,application/pdf";

const formatSize = (bytes: number) =>
  bytes < 1024 * 1024
    ? `${Math.max(1, Math.round(bytes / 1024))} KB`
    : `${(bytes / 1024 / 1024).toFixed(1)} MB`;

export function Attachments({ todoId }: { todoId: string }) {
  const inputId = useId();
  const { list, upload, remove } = useAttachments(todoId);
  const [tooBig, setTooBig] = useState(false);

  const choose = (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = ""; // so the same file can be chosen again
    if (!file) return;
    setTooBig(file.size > MAX_BYTES);
    if (file.size <= MAX_BYTES) upload.mutate(file);
  };

  const error = tooBig
    ? "The limit is 5 MB"
    : (upload.error ?? remove.error ?? list.error)?.message;
  return (
    <section aria-label="Attachments" className="space-y-2 text-sm">
      {list.isPending && <p role="status">Loading attachments…</p>}
      {list.data?.length === 0 && <p className="text-slate-500">No attachments yet.</p>}
      <ul className="space-y-1">
        {list.data?.map((file) => (
          <li key={file.id} className="flex items-center gap-2">
            <a
              className="min-w-0 truncate text-indigo-600 underline dark:text-indigo-400"
              href={api.attachmentUrl(todoId, file.id)}
              download={file.filename}
            >
              {file.filename}
            </a>
            <span className="shrink-0 text-slate-500">{formatSize(file.size)}</span>
            <button
              className="btn btn-danger ml-auto px-2 py-1"
              aria-label={`Delete file ${file.filename}`}
              disabled={remove.isPending}
              onClick={() => remove.mutate(file.id)}
            >
              Delete
            </button>
          </li>
        ))}
      </ul>
      <div>
        <label htmlFor={inputId} className="mb-1 block font-medium">
          Add a file (image or PDF, up to 5 MB)
        </label>
        <input
          id={inputId}
          type="file"
          accept={TYPES}
          disabled={upload.isPending}
          onChange={choose}
          className="block w-full text-sm file:mr-3 file:cursor-pointer file:rounded-lg file:border file:border-slate-300 file:bg-transparent file:px-3 file:py-1.5 dark:file:border-slate-700"
        />
      </div>
      {upload.isPending && <p role="status">Uploading…</p>}
      {error && (
        <p role="alert" className="error">
          {error}
        </p>
      )}
    </section>
  );
}
