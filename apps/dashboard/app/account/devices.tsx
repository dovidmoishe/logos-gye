import { Smartphone } from "lucide-react";
import type { ReactNode } from "react";

export type Device = {
  id: string;
  name: string;
  state: "paired" | "pending" | "expired";
  lastCheck: "blocked" | "open" | "unknown" | null;
  checkedAt: number | null;
};

const outcomes = {
  blocked: "Test domain blocked",
  open: "Test domain resolved",
  unknown: "Inconclusive check",
};

export function DeviceRow({
  device,
  children,
}: {
  device: Device;
  children?: ReactNode;
}) {
  const connected = device.state === "paired";
  const outcome =
    connected && device.lastCheck
      ? outcomes[device.lastCheck]
      : connected
        ? "Waiting for a safe check"
        : device.state === "expired"
          ? "Pairing pass expired"
          : "Awaiting pairing";
  return (
    <li className="workspace-device">
      <span className="icon-box" aria-hidden="true">
        <Smartphone size={18} />
      </span>
      <div className="device-info">
        <strong>{device.name}{connected ? " · " + device.id.slice(-6) : ""}</strong>
        <small>{outcome}</small>
        {connected && device.checkedAt != null && (
          <time dateTime={new Date(device.checkedAt).toISOString()}>
            {new Date(device.checkedAt).toLocaleString(undefined, {
              dateStyle: "medium",
              timeStyle: "short",
            })}
          </time>
        )}
      </div>
      {children}
    </li>
  );
}
