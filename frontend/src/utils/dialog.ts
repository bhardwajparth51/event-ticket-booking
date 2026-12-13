import { useEffect, type RefObject } from "react";

export function useDialogSync(ref: RefObject<HTMLDialogElement>, isOpen: boolean): void {
  useEffect(() => {
    const dialog = ref.current;
    if (!dialog) return;

    if (isOpen) {
      if (!dialog.open) {
        dialog.showModal();
      }
      return;
    }

    if (dialog.open) {
      dialog.close();
    }
  }, [ref, isOpen]);
}
