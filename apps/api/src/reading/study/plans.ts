import { CANON } from "./canon";

export type PlanReading = { order: number; book: string; chapter: number };
export type PlanDay = { day: number; label: string; readings: PlanReading[] };
export type Plan = { id: string; title: string; description: string; days: PlanDay[] };

type Definition = { id: string; title: string; description: string; books: [number, number]; days: number };

const definitions: Definition[] = [
  { id: "john-21", title: "The Gospel of John", description: "Meet Jesus through John's eyewitness account, one chapter a day.", books: [43, 43], days: 21 },
  { id: "proverbs-31", title: "Proverbs in a month", description: "A chapter of practical wisdom for every day of the month.", books: [20, 20], days: 31 },
  { id: "psalms-30", title: "Psalms in 30 days", description: "Pray through all 150 psalms, five a day.", books: [19, 19], days: 30 },
  { id: "gospels-30", title: "The four Gospels", description: "Matthew, Mark, Luke and John in thirty days.", books: [40, 43], days: 30 },
  { id: "new-testament-90", title: "New Testament in 90 days", description: "Every New Testament chapter in about three a day.", books: [40, 66], days: 90 },
  { id: "bible-365", title: "The Bible in a year", description: "Genesis to Revelation in 365 daily readings.", books: [1, 66], days: 365 },
];

function label(readings: PlanReading[]) {
  const groups: PlanReading[][] = [];
  for (const reading of readings) {
    const last = groups.at(-1);
    if (last && last[0].order === reading.order) last.push(reading);
    else groups.push([reading]);
  }
  return groups.map(group => {
    const first = group[0].chapter, last = group.at(-1)!.chapter;
    return first === last ? `${group[0].book} ${first}` : `${group[0].book} ${first}–${last}`;
  }).join("; ");
}

function build({ id, title, description, books: [from, to], days }: Definition): Plan {
  const chapters: PlanReading[] = CANON.slice(from - 1, to)
    .flatMap(book => Array.from({ length: book.chapters }, (_, index) => ({ order: book.order, book: book.name, chapter: index + 1 })));
  const result: PlanDay[] = [];
  for (let day = 0; day < days; day += 1) {
    // Spread chapters evenly so no day is more than one chapter longer than another.
    const readings = chapters.slice(Math.round(day * chapters.length / days), Math.round((day + 1) * chapters.length / days));
    result.push({ day: day + 1, label: label(readings), readings });
  }
  return { id, title, description, days: result };
}

export const PLANS: Plan[] = definitions.map(build);
export const findPlan = (id: string) => PLANS.find(plan => plan.id === id);
