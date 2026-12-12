import {canOperateIntegration} from "@/lib/integration/scope";
import Link from "next/link";
import {canManage} from "@/lib/auth/enrollment-config";
import { redirect } from "next/navigation";
import { getCurrentAccount } from "@/lib/auth/account";
import { signOut } from "@/app/actions/auth";
import { site } from "@/lib/site";

export const dynamic = "force-dynamic";

export default async function AccountPage() {
  const account = await getCurrentAccount();
  if (!account) redirect("/");
  return (
    <main className="account-frame">
      <header className="account-header">
        <div className="min-w-0">
          <p className="brand-mark">Loxada · {site.name}</p>
          <h1 className="mt-2 break-words text-lg font-semibold">{account.display_name}</h1>
          <p className="mt-1 text-sm text-neutral-600">{site.roles[account.role]}</p>
        </div>
        <form action={signOut}><button className="secondary-button" type="submit">Sign out</button></form>
      </header>
      {canManage(account.role) && <nav aria-label="Account management" className="mt-4 flex flex-wrap gap-3"><Link className="secondary-button" href="/account/invitations">Invitations</Link><Link className="secondary-button" href="/account/access">Account access</Link></nav>}
      {account.role === "author" && <nav className="mt-3" aria-label="Author"><Link className="secondary-button inline-block" href="/account/eligibility">Author application</Link> <Link className="secondary-button inline-block" href="/account/works">My Works</Link></nav>}
      {account.role === "administrator" && <nav className="mt-3" aria-label="Author eligibility"><Link className="secondary-button inline-block" href="/account/author-applications">Author applications</Link> <Link className="secondary-button inline-block" href="/account/works">Work submissions</Link></nav>}
      {["administrator","publisher"].includes(account.role) && <nav className="mt-3" aria-label="Acquisition"><Link className="secondary-button inline-block" href="/account/requests">{account.role==="publisher"?"Requests":"Publisher requests"}</Link></nav>}
      {canOperateIntegration(account.role) && <nav className="mt-3"><Link className="secondary-button" href="/account/connections">System connections</Link></nav>}
    </main>
  );
}
