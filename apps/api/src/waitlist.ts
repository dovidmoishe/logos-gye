import {
  BadRequestException,
  Body,
  Controller,
  HttpCode,
  Post,
} from "@nestjs/common";
import { Database } from "./db/connection";
import { waitlist } from "./db/schema";
import { isMailbox } from "./reporting/mail";

@Controller("api/waitlist")
export class WaitlistController {
  constructor(private readonly database: Database) {}

  @Post()
  @HttpCode(200)
  async join(@Body("email") input: unknown) {
    const email = typeof input === "string" ? input.trim().toLowerCase() : "";
    if (!isMailbox(email))
      throw new BadRequestException("Enter a valid email address.");
    await this.database.db
      .insert(waitlist)
      .values({ email })
      .onConflictDoNothing();
    return { joined: true };
  }
}
