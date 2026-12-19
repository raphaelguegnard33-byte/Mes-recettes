#!/usr/bin/env node
// Serveur MCP minimal (stdio) qui génère des images avec l'API Gemini de Google.
// Outil exposé : generer_image { description, fichier }
// Clé : variable GEMINI_API_KEY (dans une session cloud Claude Code, le proxy
// la remplace par la clé enregistrée dans « Network secrets », en-tête x-goog-api-key).
import { writeFile, mkdir } from "node:fs/promises";
import path from "node:path";
import readline from "node:readline";

// Les images sont enregistrées dans le dossier du projet ouvert dans Claude Code.
const RACINE = path.resolve(process.env.GEMINI_IMAGES_DIR || process.cwd());
const MODELE = process.env.GEMINI_IMAGE_MODEL || "gemini-2.5-flash-image";
const CLE = process.env.GEMINI_API_KEY || "proxy-injected";

const OUTIL = {
  name: "generer_image",
  description:
    "Crée une image avec Gemini (Google). À utiliser dès que l'utilisateur demande de créer, " +
    "générer ou dessiner une image, une photo, une illustration ou un logo. " +
    "Donner une description détaillée (de préférence en anglais). L'image est affichée et enregistrée sur l'ordinateur.",
  inputSchema: {
    type: "object",
    properties: {
      description: { type: "string", description: "Ce que l'image doit montrer." },
      fichier: { type: "string", description: "Facultatif : nom ou chemin relatif où enregistrer l'image (ex. images/tiramisu.png)." },
    },
    required: ["description"],
  },
};

async function genererImage({ description, fichier }) {
  if (!description) throw new Error("Il manque la description de l'image.");
  if (!fichier) fichier = `image-${new Date().toISOString().replace(/[:.]/g, "-")}.png`;
  const cible = path.resolve(RACINE, fichier);
  if (!cible.startsWith(RACINE + path.sep)) throw new Error("Le fichier doit rester dans le projet.");
  const rep = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${MODELE}:generateContent`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": CLE },
      body: JSON.stringify({
        contents: [{ parts: [{ text: description }] }],
        generationConfig: { responseModalities: ["IMAGE"] },
      }),
    },
  );
  const donnees = await rep.json();
  if (!rep.ok) throw new Error(`Gemini a répondu ${rep.status} : ${donnees?.error?.message ?? JSON.stringify(donnees)}`);
  const parts = donnees.candidates?.[0]?.content?.parts ?? [];
  const img = parts.find((p) => p.inlineData?.data);
  if (!img) throw new Error("Gemini n'a renvoyé aucune image : " + JSON.stringify(donnees).slice(0, 500));
  await mkdir(path.dirname(cible), { recursive: true });
  await writeFile(cible, Buffer.from(img.inlineData.data, "base64"));
  return {
    texte: `Image enregistrée : ${cible}`,
    image: { type: "image", data: img.inlineData.data, mimeType: img.inlineData.mimeType || "image/png" },
  };
}

function envoyer(msg) {
  process.stdout.write(JSON.stringify({ jsonrpc: "2.0", ...msg }) + "\n");
}

readline.createInterface({ input: process.stdin }).on("line", async (ligne) => {
  let req;
  try { req = JSON.parse(ligne); } catch { return; }
  const { id, method, params } = req;
  if (id === undefined) return; // notifications
  try {
    if (method === "initialize") {
      envoyer({ id, result: {
        protocolVersion: params?.protocolVersion ?? "2025-06-18",
        capabilities: { tools: {} },
        serverInfo: { name: "gemini-images", version: "1.1.0" },
      } });
    } else if (method === "tools/list") {
      envoyer({ id, result: { tools: [OUTIL] } });
    } else if (method === "tools/call" && params?.name === OUTIL.name) {
      try {
        const { texte, image } = await genererImage(params.arguments ?? {});
        envoyer({ id, result: { content: [image, { type: "text", text: texte }] } });
      } catch (e) {
        envoyer({ id, result: { isError: true, content: [{ type: "text", text: String(e.message ?? e) }] } });
      }
    } else if (method === "ping") {
      envoyer({ id, result: {} });
    } else {
      envoyer({ id, error: { code: -32601, message: `Méthode inconnue : ${method}` } });
    }
  } catch (e) {
    envoyer({ id, error: { code: -32603, message: String(e.message ?? e) } });
  }
});
