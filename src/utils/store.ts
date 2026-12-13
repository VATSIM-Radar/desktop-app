import Store from 'electron-store';

export const store = new Store<{
    // Legacy window state, read only during migration to Electron persistence.
    width: number;
    height: number;
    x: number;
    y: number;
    maximized: boolean;
    windowStatePersistenceInitialized: boolean;
    tray: boolean;
    lastUrl: string;
}>();
