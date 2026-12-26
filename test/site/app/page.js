import { send } from "./actions";

export const dynamic = "force-dynamic";

// Two kinds of action: one of a file, and one that carries something inside, encrypted.
export default function Page() {
  const inside = "carried";
  async function carry(form) {
    "use server";
    const { redirect } = await import("next/navigation");
    redirect(`/done?said=${encodeURIComponent(form.get("said"))}&inside=${inside}`);
  }
  return (
    <main>
      <p>version one</p>
      <form id="plain" action={send}>
        <input name="said" />
      </form>
      <form id="carry" action={carry}>
        <input name="said" />
      </form>
    </main>
  );
}
