# NotProtonCO

This is an unofficial fork of [NotProton](https://github.com/NotProtonNot/NotProton) that can also run on Wine built from the source CodeWeavers publishes for CrossOver, so it works without a copy of CrossOver. See [Building CrossOver's Wine from source](#building-crossovers-wine-from-source).

> [!WARNING]
> **AI disclaimer:** the changes this fork makes to NotProton, including the code, the patches to Wine, the tests and this notice, were written by an AI (Claude, by Anthropic) at the request of the fork's owner. They have been tested with small test programs and a couple of real games launched from Steam, all on one Mac, and may contain mistakes. Use them at your own risk.
>
> Please do not report problems with this fork to NotProton or CodeWeavers. Neither is involved with it.

The rest of this README is NotProton's own, apart from the parts about building Wine from source. The Homebrew cask and the releases it mentions are the original NotProton, which does not have these changes.

# NotProton

NotProton enables the Steam Play experience from Linux Steam in the macOS Steam client.

This is done by forcibly enabling the Steam Play functionality in macOS Steam (which is
present and inert) as well as by porting some components of Valve's Proton to macOS.

This tool is intended to be used with the stable Steam Client as well as the beta Steam Client (version 1795048523) paired with **CrossOver 26.3 or CrossOver [Preview](https://www.codeweavers.com/preview)**.

Supporting specifically CrossOver is a design goal of this project. Better support for modifying CrossOver (using custom builds of DXMT/patched D3DMetal/MacGameVideoFix) will come in a future update, but support for alternatives to CrossOver itself is not planned.

You can also use NotProton without a copy of CrossOver, with Wine built from [the source CodeWeavers publishes](https://www.codeweavers.com/crossover/source) for CrossOver 26.3. See [Building CrossOver's Wine from source](#building-crossovers-wine-from-source).

Both the FEX and the Rosetta versions are supported. I recommend installing the FEX version of CrossOver Preview, as it includes both the FEX version as well as the Rosetta one. 

I further recommend going into Steam Settings - Compatibility and selecting the ARM64 variant of CrossOver Preview as your default compatibility tool. You can select Rosetta on a per game basis by right clicking a game in Steam, going into Properties - Compatibility and selecting Rosetta there.

If a game has a native macOS version as well as a Windows one, Steam will download the macOS version. To override this behavior, right click on the game, select Properties, select Compatibility. Enable 'Force the use of a specific Steam Play compatibility tool'. Select whichever version of CrossOver you want to do use. That will make Steam download the Windows version. Unchecking the 'Force the use...' box or selecting 'No Compatibility Tool' in the drop down list will revert to the macOS version of the game, with the specifics there varying based on your Steam version.

**Valve Anti-Cheat is not supported.** Proton itself does not support VAC in Valve titles; Valve ships native Linux ports instead. VAC titles will launch in Insecure Mode and will not allow matchmaking. 

**This project now has a brew cask.** For brew users, you can install via ``brew install --cask notprotonnot/notproton/notproton``

Please read NOTICE for license information.

Please open issue reports with any issues, but issue reports must be human written. You can include any AI-driven diagnostics you may have done, but the actual issue report itself **must** be human written. PRs are welcome and encouraged.

There are many people who worked on similar ideas, similar projects. I did not base NotProton on their work, but I still want to 
give thanks to the people who came before me:

[Nat Brown](https://github.com/natbro) made [Kaon](https://github.com/natbro/kaon), which is similar in goals to NotProton.

mont127's [Neutron](https://github.com/mont127/Neutron) is also a similar idea, but implemented differently. 

[Gio](https://github.com/giodotblue) was working enabling Steam Play inside of Steam on macOS prior to the release of NotProton itself. 
I would have done things differently had I been aware of that. 

Thanks to everyone who has positively contributed to macOS gaming. 

Developer Notes:

As far as the source structure goes, the macOS app itself is located in the ```app``` folder. The core logic is in ```dylib```.
```lsteamclient``` is a macOS port of Valve's lsteamclient. ```steam-shim```is a port of Valve's
steam-helper from Proton 9.0. ntdll-patch patches the copy of CrossOver that the app
makes/places in the ```~/Library/Application Support/notproton/runners/``` folder so that
lsteamclient is loaded.

### Building CrossOver's Wine from source

```
brew install mingw-w64 bison flex
make winecx-install
```

This builds ```~/Applications/WineCX.app```. Open NotProton and set it up like a copy of CrossOver. It shows up in Steam as "CrossOver 26.3 - Open Source" and needs no CrossOver license. After building it again, choose Reinstall in NotProton.

CrossOver has parts that are not open source, so this build does less than CrossOver does:

- There is no D3DMetal, which belongs to Apple. Direct3D 10 and 11 use DXMT by default, or DXVK or WineD3D if you pick them. Direct3D 12 only has Wine's own vkd3d, so expect most DirectX 12 games not to work.
- There is no ARM64 version. It runs under Rosetta.
- CrossOver's database of per-game fixes is not included.

The build scripts and the patches made to CodeWeavers' source are in ```winecx```. ```steam-bridge``` loads lsteamclient, which is what ntdll-patch does to a copy of CrossOver. ```backend-path``` lets NotProton choose the graphics backend. ```moltenvk-wow64``` fixes Vulkan in 32-bit games. ```nv12-video``` lets games that only play video as NV12, such as Unreal ones, find it, and decodes to memory when the graphics backend has no NV12 textures, as DXMT doesn't.

Documentation for the plugin system is over at the Wiki. Example plugins are in ```examples```.
