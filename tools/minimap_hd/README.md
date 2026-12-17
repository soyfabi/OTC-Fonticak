# Global860 compact HD minimap

Windows players use **Options → Minimap → Download Map HD**. After installing
the map, they can choose **Download Animations**. The existing animation
preference controls playback in the minimap and Cyclopedia. The client checks
size and SHA-256 before installing each ZIP under `data/minimap_hd/map_hd`
or `data/minimap_hd/animations` in the player profile. Leave these directories
out of client distributions. Existing v2 maps supply the first frame of each
sequence. Additional frames require the optional v3 download. The v1 downloads
target a different world and are ignored.

## Build the compact package

Use the 16 exported floor command files, types.txt and signatures.txt from
`export_animation.lua` with the matching Global860 overview directory
(index.txt and PNGs for levels 16 and above). Use the exact same 8.60
DAT and 32-pixel RGB extended SPR in the client and the export.

```powershell
python tools/minimap_hd/package_global860.py <animation-source> <global860-hd> global860-map-v3.zip global860-animations-v3.zip
```

The generator uses the Python 3.11+ standard library. It requires new
output files and prints the sizes and SHA-256 hashes. For a new version,
publish both ZIPs under a new tag and update HdPacks in src/client/minimap.cpp.
Verify the download, animation switch, floor changes and restart in an
isolated client profile before distributing a new binary.

The archive stores little-endian data. Each sequences.bin entry has one
byte for the phase count followed by one uint32 sprite ID per phase.
The v3 base always has one phase. Each optional phases.bin record has a
uint16 sequence index, a uint8 additional frame count and that many uint32 IDs.
Each blocks/z-x-y.bin covers 64×64 tiles in 16 row-major chunks. Each chunk
starts with its uint32 byte length followed by draw commands in layer order.
A command holds two signed int16 pixel offsets and a uint32 sequence index.
The renderer reads nearby chunks on demand and uses prebuilt overview
images at distant zoom levels. The package excludes the OTBM, player
data and server scripts.

## Legacy PNG export and manual installations

The client reads optional animation atlases from `data/minimap_hd/animation`.
Generate them from the same world, OTB, DAT and SPR used for the static HD pack.
Copy the actual DAT and SPR into the offline workspace. Matching header
signatures alone do not establish that two asset files have the same contents.

1. Prepare AstraClient's offline export workspace as in its
   `tools/minimap_hd/Export-Pack.ps1`. Use `export_animation.lua` as the
   workspace's `test.lua` and use a new profile name in its `init.lua`
   bootstrap so that `animation-source` does not already exist.
2. Run the AstraClient binary with `--test` in that workspace. Its
   `[HD ANIMATION] OUTPUT:` log line gives the source directory.
3. With Pillow and NumPy installed, generate the animation directory:

   ```text
   python tools/minimap_hd/build_animation.py <animation-source> <Tibia.spr> data/minimap_hd <new-output-directory>
   ```

4. Install the generated directory as `data/minimap_hd/animation`.

The exporter uses the extended 32-bit 8.60 SPR format with 32-pixel RGB sprites.
The generator leaves a chunk static if the pixels it would animate differ
between the reconstructed first frame and the existing HD pack.

## Full global maps

Large maps can be exported one floor at a time from OTBM shards built from
the same source world. The native base should contain `index.base.txt` and
the level 1 PNGs under `floor-0` through `floor-15`. Combine it with the
existing overview and export the animation source with the same assets:

```powershell
python tools/minimap_hd/merge_detail.py <overview> <native-base> <world.otbm> <items.otb> <new-hd-directory>
tools/minimap_hd/Export-AnimationSource.ps1 -AstraPath <AstraClient> -AssetsPath <matching-data-directory> -FloorMapsPath <floor-otbm-directory> -ItemsPath <items.otb> -OutputPath <new-animation-source>
python tools/minimap_hd/build_animation.py <animation-source> <Tibia.spr> <hd-directory> <hd-directory>/animation --jobs 3
```

Put the combined directory in the client's user data folder as
`data/minimap_hd`. Use a client build that supports the larger index.


**Uninstall** moves a manually installed map or animation pack to a backup
folder under the client's user `data` directory. Uninstalling the manual HD
map also moves the animations inside it.
