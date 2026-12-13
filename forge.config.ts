import type { ForgeConfig } from '@electron-forge/shared-types';
import { chmodSync, copyFileSync, existsSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { dirname, extname, join } from 'path';
import { MakerDeb } from '@electron-forge/maker-deb';
import { MakerDMG } from '@electron-forge/maker-dmg';
import { MakerRpm } from '@electron-forge/maker-rpm';
import { MakerSquirrel } from '@electron-forge/maker-squirrel';
import { MakerZIP } from '@electron-forge/maker-zip';
import { PublisherS3 } from '@electron-forge/publisher-s3';
import VitePlugin from '@electron-forge/plugin-vite';

const { version } = JSON.parse(readFileSync('package.json', 'utf8')) as { version: string };
const releaseChannel = process.env.RELEASE_CHANNEL === 'next' ? 'next' : 'prod';
const isNextRelease = releaseChannel === 'next';
const appDomain = process.env.VITE_DOMAIN ?? (isNextRelease ? 'https://next.vatsim-radar.com' : 'https://vatsim-radar.com');
const appDisplayName = isNextRelease ? 'VATSIM Radar Next' : 'VATSIM Radar';
const updateBaseUrl = process.env.VITE_UPDATE_BASE_URL ?? `https://r2.vatsim-radar.com/app/${ releaseChannel }`;
const cloudflareR2AccountId = process.env.CLOUDFLARE_R2_ACCOUNT_ID;
const cloudflareR2Endpoint = process.env.CLOUDFLARE_R2_ENDPOINT ??
    (cloudflareR2AccountId ? `https://${ cloudflareR2AccountId }.r2.cloudflarestorage.com` : undefined);
const targetArch = process.env.TARGET_ARCH ??
    process.argv.find(argument => argument.startsWith('--arch='))?.slice('--arch='.length) ??
    process.arch;

const getUpdateBaseUrl = (platform: string, arch: string) => `${ updateBaseUrl }/${ platform }/${ arch }`;

const linuxPackageOptions = {
    name: 'vatsim-radar',
    productName: appDisplayName,
    genericName: appDisplayName,
    description: `${ appDisplayName } desktop application`,
    productDescription: `Desktop wrapper for ${ appDisplayName }.`,
    homepage: appDomain,
    bin: 'vatsim-radar',
    icon: join('src', 'assets', 'icon.png'),
    categories: ['Network' as const],
    mimeType: ['x-scheme-handler/vatsim-radar'],
    // Use one valid entry for both formats (the upstream RPM template duplicates StartupWMClass).
    desktopTemplate: join(process.cwd(), 'scripts', 'linux', 'vatsim-radar.desktop.ejs'),
};

const getArtifactName = (artifactPath: string, platform: string, arch: string) => {
    const extension = extname(artifactPath);

    if (extension === '.exe') return `vatsim-radar-${ platform }-${ arch }.exe`;
    if (extension === '.dmg') return `vatsim-radar-${ platform }-${ arch }.dmg`;
    if (extension === '.deb') return `vatsim-radar-${ platform }-${ arch }.deb`;
    if (extension === '.rpm') return `vatsim-radar-${ platform }-${ arch }.rpm`;
    if (extension === '.zip') return `vatsim-radar-${ platform }-${ arch }.zip`;

    return undefined;
};

const config: ForgeConfig = {
    packagerConfig: {
        asar: true,
        name: appDisplayName,
        executableName: 'vatsim-radar',
        overwrite: true,
        prune: true,
        icon: process.env.PACKAGER_ICON ?? './src/assets/favicon.ico',
        extraResource: ['./src/assets'],
    },
    outDir: 'out',
    rebuildConfig: {
        force: true,
    },
    plugins: [
        new VitePlugin({
            build: [
                {
                    entry: 'src/app.ts',
                    config: 'vite.main.config.ts',
                    target: 'main',
                },
                {
                    entry: 'src/preload.ts',
                    config: 'vite.main.config.ts',
                    target: 'preload',
                },
            ],
            renderer: [],
        }),
    ],
    makers: [
        new MakerSquirrel({
            name: 'vatsim_radar_desktop',
            title: appDisplayName,
            description: appDisplayName,
            authors: 'Danila Rodichkin, VATSIM Radar Contributors',
            owners: 'Danila Rodichkin',
            iconUrl: `${ appDomain }/favicon.ico`,
            setupIcon: join('src', 'assets', 'favicon.ico'),
            setupExe: 'vatsim-radar-win32-x64.exe',
            version,
        }, ['win32']),
        new MakerDMG({
            name: `${ appDisplayName }-${ version }`,
            icon: process.env.MAC_INSTALLER_ICON ?? join('src', 'assets', 'icon.png'),
            format: 'ULFO',
        }, ['darwin']),
        new MakerZIP({
            macUpdateManifestBaseUrl: getUpdateBaseUrl('darwin', targetArch),
        }, ['win32', 'darwin', 'linux']),
        new MakerDeb({
            options: {
                ...linuxPackageOptions,
                maintainer: 'Danila Rodichkin',
                depends: ['libasound2t64 | libasound2'],
            },
        }),
        new MakerRpm({
            options: {
                ...linuxPackageOptions,
                // Require the library capability, not a distribution-specific ALSA package name.
                requires: ['libasound.so.2()(64bit)'],
            },
        }),
    ],
    hooks: {
        postPackage: async (_config, { platform, outputPaths }) => {
            if (platform !== 'linux') return;

            const desktopId = isNextRelease ? 'vatsim-radar-next-portable.desktop' : 'vatsim-radar-portable.desktop';
            const installer = readFileSync(join('scripts', 'linux', 'install-desktop.sh'), 'utf8')
                .replaceAll('@APP_NAME@', appDisplayName)
                .replaceAll('@DESKTOP_ID@', desktopId);

            for (const outputPath of outputPaths) {
                writeFileSync(join(outputPath, 'install-desktop.sh'), installer, { mode: 0o755 });
                copyFileSync(join('scripts', 'linux', 'launch.sh'), join(outputPath, 'launch.sh'));
                chmodSync(join(outputPath, 'launch.sh'), 0o755);
                copyFileSync(join('docs', 'linux.md'), join(outputPath, 'README-linux.md'));
            }
        },
        postMake: async (_config, makeResults) => {
            for (const makeResult of makeResults) {
                makeResult.artifacts = makeResult.artifacts.map(artifactPath => {
                    const artifactName = getArtifactName(artifactPath, makeResult.platform, makeResult.arch);
                    if (!artifactName) return artifactPath;

                    const renamedPath = join(dirname(artifactPath), artifactName);
                    if (artifactPath === renamedPath) return artifactPath;

                    if (existsSync(renamedPath)) {
                        return renamedPath;
                    }

                    renameSync(artifactPath, renamedPath);
                    return renamedPath;
                });
            }

            return makeResults;
        },
    },
    publishers: [
        new PublisherS3({
            bucket: process.env.CLOUDFLARE_R2_BUCKET ?? 'tiles',
            folder: `app/${ releaseChannel }`,
            endpoint: cloudflareR2Endpoint,
            region: process.env.CLOUDFLARE_R2_REGION ?? 'auto',
            accessKeyId: process.env.CLOUDFLARE_R2_ACCESS_KEY_ID,
            secretAccessKey: process.env.CLOUDFLARE_R2_SECRET_ACCESS_KEY,
            omitAcl: true,
            s3ForcePathStyle: true,
            releaseFileCacheControlMaxAge: 60,
        }),
    ],
};

export default config;
