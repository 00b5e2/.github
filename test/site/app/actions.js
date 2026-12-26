"use server";
import { redirect } from "next/navigation";

export async function send(form) {
  redirect(`/done?said=${encodeURIComponent(form.get("said"))}`);
}
