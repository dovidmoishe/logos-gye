export type CanonBook = { order: number; name: string; abbreviation: string; chapters: number; testament: "OLD" | "NEW" };

const books: [string, string, number][] = [
  ["Genesis", "Gen", 50], ["Exodus", "Exod", 40], ["Leviticus", "Lev", 27], ["Numbers", "Num", 36],
  ["Deuteronomy", "Deut", 34], ["Joshua", "Josh", 24], ["Judges", "Judg", 21], ["Ruth", "Ruth", 4],
  ["1 Samuel", "1 Sam", 31], ["2 Samuel", "2 Sam", 24], ["1 Kings", "1 Kgs", 22], ["2 Kings", "2 Kgs", 25],
  ["1 Chronicles", "1 Chr", 29], ["2 Chronicles", "2 Chr", 36], ["Ezra", "Ezra", 10], ["Nehemiah", "Neh", 13],
  ["Esther", "Esth", 10], ["Job", "Job", 42], ["Psalms", "Ps", 150], ["Proverbs", "Prov", 31],
  ["Ecclesiastes", "Eccl", 12], ["Song of Solomon", "Song", 8], ["Isaiah", "Isa", 66], ["Jeremiah", "Jer", 52],
  ["Lamentations", "Lam", 5], ["Ezekiel", "Ezek", 48], ["Daniel", "Dan", 12], ["Hosea", "Hos", 14],
  ["Joel", "Joel", 3], ["Amos", "Amos", 9], ["Obadiah", "Obad", 1], ["Jonah", "Jonah", 4],
  ["Micah", "Mic", 7], ["Nahum", "Nah", 3], ["Habakkuk", "Hab", 3], ["Zephaniah", "Zeph", 3],
  ["Haggai", "Hag", 2], ["Zechariah", "Zech", 14], ["Malachi", "Mal", 4], ["Matthew", "Matt", 28],
  ["Mark", "Mark", 16], ["Luke", "Luke", 24], ["John", "John", 21], ["Acts", "Acts", 28],
  ["Romans", "Rom", 16], ["1 Corinthians", "1 Cor", 16], ["2 Corinthians", "2 Cor", 13], ["Galatians", "Gal", 6],
  ["Ephesians", "Eph", 6], ["Philippians", "Phil", 4], ["Colossians", "Col", 4], ["1 Thessalonians", "1 Thess", 5],
  ["2 Thessalonians", "2 Thess", 3], ["1 Timothy", "1 Tim", 6], ["2 Timothy", "2 Tim", 4], ["Titus", "Titus", 3],
  ["Philemon", "Phlm", 1], ["Hebrews", "Heb", 13], ["James", "Jas", 5], ["1 Peter", "1 Pet", 5],
  ["2 Peter", "2 Pet", 3], ["1 John", "1 John", 5], ["2 John", "2 John", 1], ["3 John", "3 John", 1],
  ["Jude", "Jude", 1], ["Revelation", "Rev", 22],
];

export const CANON: CanonBook[] = books.map(([name, abbreviation, chapters], index) => ({
  order: index + 1, name, abbreviation, chapters, testament: index < 39 ? "OLD" : "NEW",
}));

const extraAliases: Record<number, string[]> = {
  1: ["gn", "ge"], 2: ["ex"], 4: ["nm", "nu"], 5: ["dt"], 7: ["jdg", "jg"], 18: ["jb"],
  19: ["psalm", "psa", "pss", "psm"], 20: ["pr", "prv"], 21: ["ecc", "qoh"], 22: ["song of songs", "sos", "canticles"],
  40: ["mt"], 41: ["mk", "mrk"], 42: ["lk"], 43: ["jn", "jhn"], 45: ["ro", "rm"], 57: ["phm"],
  59: ["jm"], 62: ["1 jn"], 63: ["2 jn"], 64: ["3 jn"], 66: ["revelations", "rv", "apocalypse"],
};

const normalize = (value: string) =>
  value.toLowerCase().replace(/\./g, "").replace(/^(i{1,3})\s+/, (_, roman: string) => `${roman.length} `)
    .replace(/^(first|second|third)\s+/, word => `${["first", "second", "third"].indexOf(word.trim()) + 1} `)
    .replace(/^([123])(?=[a-z])/, "$1 ").replace(/\s+/g, " ").trim();

const aliases = new Map<string, number>();
for (const book of CANON) {
  for (const alias of [book.name, book.abbreviation, ...(extraAliases[book.order] ?? [])]) {
    aliases.set(normalize(alias), book.order);
  }
}

export function findBook(name: string): CanonBook | undefined {
  const key = normalize(name);
  const exact = aliases.get(key);
  if (exact) return CANON[exact - 1];
  // Unambiguous prefixes such as "Gal" or "Philip" also work.
  const matches = CANON.filter(book => normalize(book.name).startsWith(key) && key.length >= 3);
  return matches.length === 1 ? matches[0] : undefined;
}

export type ParsedReference = { book: CanonBook; chapter: number; verseStart?: number; verseEnd?: number };

const referencePattern = /^\s*((?:[123]|i{1,3}|first|second|third)?\s*[a-z][a-z .]*?)\s*(\d{1,3})(?:\s*[:.]\s*(\d{1,3})(?:\s*[-–]\s*(\d{1,3}))?)?\s*$/i;

export function parseReference(input: string): ParsedReference | undefined {
  const match = referencePattern.exec(input);
  if (!match) return undefined;
  const book = findBook(match[1]);
  const chapter = Number(match[2]);
  if (!book || chapter < 1 || chapter > book.chapters) return undefined;
  const verseStart = match[3] ? Number(match[3]) : undefined;
  const verseEnd = match[4] ? Number(match[4]) : verseStart;
  if (verseStart !== undefined && (verseStart < 1 || (verseEnd ?? 0) < verseStart)) return undefined;
  return { book, chapter, verseStart, verseEnd };
}

export type ChapterRef = { order: number; chapter: number };

export function neighbours(order: number, chapter: number): { previous: ChapterRef | null; next: ChapterRef | null } {
  const book = CANON[order - 1];
  const previous = chapter > 1 ? { order, chapter: chapter - 1 }
    : order > 1 ? { order: order - 1, chapter: CANON[order - 2].chapters } : null;
  const next = chapter < book.chapters ? { order, chapter: chapter + 1 }
    : order < CANON.length ? { order: order + 1, chapter: 1 } : null;
  return { previous, next };
}
