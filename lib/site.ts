export const site = {
  "slug": "mangalightnovel",
  "name": "MangaLightNovel",
  "projectRef": "uiwwpxxeperqjmcqcnme",
  "accent": "#853c2b",
  "background": "#faf2eb",
  "roles": {
    "administrator": "Department Administrator",
    "reader": "Reader",
    "author": "Author",
    "publisher": "Publisher"
  }
} as const;
export type AccountRole = keyof typeof site.roles;
export function isRole(value: unknown): value is AccountRole {
  return typeof value === "string" && Object.hasOwn(site.roles, value);
}
