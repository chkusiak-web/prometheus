// The app's store touches localStorage on import; give Node an in-memory one.
const mem = new Map<string, string>()
;(globalThis as Record<string, unknown>).localStorage ??= { getItem: (k: string) => mem.get(k) ?? null, setItem: (k: string, v: string) => void mem.set(k, v), removeItem: (k: string) => void mem.delete(k) }
;(globalThis as Record<string, unknown>).addEventListener ??= () => {}
