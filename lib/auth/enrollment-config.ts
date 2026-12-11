import { site, type AccountRole } from "@/lib/site";
export const origin = "https://mangalightnovelv3.vercel.app";
export const managerRole: AccountRole = "administrator";
export const issuableRoles: AccountRole[] = ["reader","author","publisher"];
export const selfRoles: AccountRole[] = ["reader","author"];
export const canManage = (role: AccountRole) => role === managerRole;
export const recoveryCookie = "loxada-" + site.slug + "-recovery";
