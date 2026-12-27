# HomericMeter

Capturing a citable body of Versions and Exemplars that will allow analysis of Homeric language that includes considerations of poetic meter.

## Julia pilot

The Julia package reads the CEX texts in `Texts/`, generates weighted metrical candidates, and writes citable syllables, quantities, feet, half-lines, metrical phenomena, and alignment indexes as CEX.

```sh
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. bin/homeric_meter.jl scan --selection config/pilot.toml --output data/pilot
julia --project=. bin/homeric_meter.jl show tlg0012.tlg001.allen 1.1
julia --project=. -e 'using Pkg; Pkg.test()'
```

See [the pilot documentation](docs/pilot.md) for data conventions, comparison results, and limitations.

## Offline viewer

Open [viewer/index.html](viewer/index.html) in a web browser to read the bundled pilot data or load other CEX files. No build step or internet connection is required. See [the viewer documentation](viewer/README.md) for details.

The scanner is based on the weighted method of [epilanthanomai/hexameter](https://github.com/epilanthanomai/hexameter). That repository has no license file; none of its code or data is included here.
