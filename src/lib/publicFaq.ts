import { PUBLIC_PLANS, fcfa } from "./publicPricing";

// Visible questions and answers on the home page, mirrored in index.html's FAQ data and public/llms-full.txt.
const price = (id: string) => fcfa(PUBLIC_PLANS.find((p) => p.id === id)!.monthly);

export const PUBLIC_FAQ = {
  fr: {
    title: "Questions fréquentes sur EvalScol Africa",
    items: [
      { q: "Qu'est-ce qu'EvalScol Africa ?",
        a: "EvalScol Africa est une plateforme en ligne de gestion scolaire conçue pour les écoles d'Afrique francophone. Elle réunit la gestion des élèves et des enseignants, la saisie des notes, les bulletins PDF, un portail pour les parents et le paiement des frais de scolarité par mobile money. Elle est conçue par l'entreprise 2KK Technologie." },
      { q: "Combien coûte EvalScol Africa ?",
        a: `EvalScol propose un essai gratuit de 14 jours, puis des forfaits à ${price("standard")} FCFA/mois (Standard, jusqu'à 300 élèves), ${price("professional")} FCFA/mois (Professional, jusqu'à 1000 élèves) et ${price("enterprise")} FCFA/mois (Enterprise, élèves illimités). En facturation annuelle, 1 mois est offert : 11 mois payés pour 12 mois d'accès.` },
      { q: "Comment EvalScol empêche-t-il la manipulation des notes ?",
        a: "Chaque note est verrouillée dès sa saisie. Seule la direction de l'école peut la corriger, avec un motif obligatoire, et chaque correction est enregistrée dans un journal qui garde l'ancienne note, la nouvelle, l'auteur, la date et l'heure. Une période clôturée ne peut plus être modifiée." },
      { q: "Quels modes de paiement sont acceptés ?",
        a: "EvalScol accepte les paiements par mobile money (Orange Money, MTN Money, Moov Money) et par carte bancaire (Visa, Mastercard) via Paystack." },
      { q: "Dans quels pays EvalScol est-il disponible ?",
        a: "EvalScol Africa est disponible en Côte d'Ivoire, au Sénégal, au Bénin, au Togo et dans toute l'Afrique francophone. Le siège est à Abidjan, en Côte d'Ivoire." },
      { q: "Faut-il installer un logiciel pour utiliser EvalScol ?",
        a: "Non. EvalScol fonctionne dans un navigateur, sur ordinateur, tablette ou téléphone, et reste utilisable avec une connexion internet faible." },
    ],
  },
  en: {
    title: "Frequently asked questions about EvalScol Africa",
    items: [
      { q: "What is EvalScol Africa?",
        a: "EvalScol Africa is an online school management platform built for schools in French-speaking Africa. It brings together student and teacher records, grade entry, PDF report cards, a parent portal and school fee payments by mobile money. It is designed by 2KK Technologie." },
      { q: "How much does EvalScol Africa cost?",
        a: `EvalScol offers a 14-day free trial, then plans at ${price("standard")} FCFA/month (Standard, up to 300 students), ${price("professional")} FCFA/month (Professional, up to 1000 students) and ${price("enterprise")} FCFA/month (Enterprise, unlimited students). With yearly billing, 1 month is free: 11 months paid for 12 months of access.` },
      { q: "How does EvalScol prevent grade tampering?",
        a: "Every grade is locked as soon as it is entered. Only the school's management can correct it, with a mandatory reason, and each correction is recorded in a log that keeps the old grade, the new one, the author, the date and the time. A closed term can no longer be changed." },
      { q: "Which payment methods are accepted?",
        a: "EvalScol accepts mobile money (Orange Money, MTN Money, Moov Money) and bank cards (Visa, Mastercard) through Paystack." },
      { q: "In which countries is EvalScol available?",
        a: "EvalScol Africa is available in Côte d'Ivoire, Senegal, Benin, Togo and across French-speaking Africa. Its head office is in Abidjan, Côte d'Ivoire." },
      { q: "Do I need to install software to use EvalScol?",
        a: "No. EvalScol runs in a browser on a computer, tablet or phone, and stays usable on a slow internet connection." },
    ],
  },
} as const;
