using HomericMeter

try
    exit(HomericMeter.main(ARGS))
catch e
    if e isa ArgumentError || e isa KeyError
        println(stderr, "Error: ", sprint(showerror, e))
        exit(1)
    else
        rethrow()
    end
end
