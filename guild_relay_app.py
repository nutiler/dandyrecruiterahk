"""The local Discord relay panel opened by DandyRecruiter Helper."""

import argparse
import ctypes
from ctypes import wintypes
import queue
import threading
import tkinter as tk
from tkinter import ttk

from guild_relay_worker import enable_dpi_awareness, run_relay


class RelayPanel:
    def __init__(self, root, hwnd, helper_pid):
        self.root = root
        self.hwnd = hwnd
        self.parent = ctypes.windll.kernel32
        self.parent.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
        self.parent.OpenProcess.restype = wintypes.HANDLE
        self.parent.WaitForSingleObject.argtypes = (wintypes.HANDLE, wintypes.DWORD)
        self.parent.WaitForSingleObject.restype = wintypes.DWORD
        self.parent.CloseHandle.argtypes = (wintypes.HANDLE,)
        self.parent_handle = self.parent.OpenProcess(0x00100000, False, helper_pid)
        self.worker = None
        self.stop = threading.Event()
        self.updates = queue.SimpleQueue()
        self.closing = False

        root.title("DandyRecruiter Guild Discord Relay")
        root.resizable(False, False)
        root.protocol("WM_DELETE_WINDOW", self.close)
        root.bind("<Escape>", lambda _event: self.close())

        pane = ttk.Frame(root, padding=20)
        pane.grid(sticky="nsew")
        pane.columnconfigure(0, weight=1)
        ttk.Label(pane, text="Guild Discord Relay", font=("Segoe UI", 15, "bold")).grid(sticky="w")
        ttk.Label(pane, text="Run /dandyguildrelay live in WoW. After starting the relay here, "
                  "return to WoW and leave its relay panel visible.",
                  wraplength=390, justify="left").grid(sticky="w", pady=(5, 14))

        self.character = tk.StringVar()
        self.guild = tk.StringVar()
        self.channel = tk.StringVar()
        self.webhook = tk.StringVar()
        fields = (
            ("Character name", self.character, ""),
            ("Guild name", self.guild, ""),
            ("Discord channel link", self.channel, ""),
            ("Discord webhook URL", self.webhook, "●"),
        )
        self.fields = []
        for label, value, mask in fields:
            ttk.Label(pane, text=label).grid(sticky="w")
            field = ttk.Entry(pane, textvariable=value, show=mask, width=52)
            field.grid(sticky="ew", pady=(4, 10))
            self.fields.append(field)

        controls = ttk.Frame(pane)
        controls.grid(sticky="w")
        self.start_button = ttk.Button(controls, text="Start relay", command=self.start)
        self.start_button.grid(row=0, column=0)
        self.stop_button = ttk.Button(controls, text="Stop", command=self.request_stop, state="disabled")
        self.stop_button.grid(row=0, column=1, padx=(8, 0))
        self.status = tk.StringVar(value="Stopped")
        ttk.Label(pane, textvariable=self.status, wraplength=390, justify="left").grid(
            sticky="w", pady=(12, 0)
        )
        self.fields[0].focus_set()

        if self.parent_handle:
            root.after(200, self.refresh)
        else:
            self.start_button.state(["disabled"])
            self.status.set("Open Guild Discord Relay from the running DandyRecruiter Helper.")

    def start(self):
        if self.worker is not None or self.closing:
            return
        character = self.character.get().strip()
        guild = self.guild.get().strip()
        channel = self.channel.get().strip()
        webhook = self.webhook.get().strip()
        for field, value, prompt in zip(self.fields, (character, guild, channel, webhook), (
            "Enter the name of the WoW character running the relay.",
            "Enter the character's guild name.",
            "Paste the Discord channel link from Copy Channel Link.",
            "Paste the incoming webhook URL for that channel.",
        )):
            if not value:
                self.status.set(prompt)
                field.focus_set()
                return
        self.webhook.set("")
        for field in self.fields:
            field.state(["disabled"])
        self.start_button.state(["disabled"])
        self.stop_button.state(["!disabled"])
        self.stop.clear()
        self.status.set("Checking Discord. Return to the WoW window with the relay panel visible.")
        self.worker = threading.Thread(target=self.run, args=(webhook, character, guild, channel), daemon=True)
        self.worker.start()

    def run(self, webhook, character, guild, channel):
        try:
            run_relay(webhook, self.hwnd, character, guild, channel, self.stop, self.updates.put)
        except Exception:
            self.updates.put("The relay stopped unexpectedly. Check Discord for the last confirmed post before restarting.")

    def request_stop(self):
        self.stop.set()
        self.stop_button.state(["disabled"])
        if self.worker is not None:
            self.status.set("Stopping. Any request already sent is allowed to return a receipt.")

    def refresh(self):
        if not self.closing and self.parent.WaitForSingleObject(self.parent_handle, 0) != 258:
            self.close()
            if self.worker is None:
                return
        while True:
            try:
                update = self.updates.get_nowait()
            except queue.Empty:
                break
            self.status.set(update)
        if self.worker is not None and not self.worker.is_alive():
            self.worker = None
            if self.closing:
                self.destroy()
                return
            for field in self.fields:
                field.state(["!disabled"])
            self.start_button.state(["!disabled"])
            self.stop_button.state(["disabled"])
        self.root.after(200 if self.worker is not None else 750, self.refresh)

    def close(self):
        if self.worker is None:
            self.destroy()
            return
        self.closing = True
        self.request_stop()
        self.root.withdraw()

    def destroy(self):
        self.webhook.set("")
        if self.parent_handle:
            self.parent.CloseHandle(self.parent_handle)
            self.parent_handle = None
        self.root.destroy()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--wow-hwnd", required=True, type=int)
    parser.add_argument("--helper-pid", required=True, type=int)
    options = parser.parse_args()
    if options.wow_hwnd <= 0 or options.helper_pid <= 0:
        parser.error("Expected a running DandyRecruiter Helper and WoW Forever window")
    enable_dpi_awareness()
    root = tk.Tk()
    RelayPanel(root, options.wow_hwnd, options.helper_pid)
    root.mainloop()


if __name__ == "__main__":
    main()
