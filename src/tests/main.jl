using Pkg; Pkg.activate("..")

include("../problem.jl")
include("../models.jl")
include("../builder.jl")

using .Problem: HydroDispatchProblem,
    FCFCutsApproximation,
    TruncatedNormal,
    InflowVariable,
    Hydro,
    Thermal

using .Models: LDRModel,
    SDDPModel,
    TimeLimit,
    Expectation,
    OutOfSampleSimulationScheme,
    SumBreakpoints

cuts = FCFCutsApproximation(
    [-300.0; -600.0; -1200.0; -2500.0; -7800.0;;],
    [75000.0, 135000.0, 210000.0, 310000.0, 390000.0]
)

inflow_variables = Dict(
    1 => [
        InflowVariable(:inflow1, TruncatedNormal(60,0,(60,60)), 1, 1),
        InflowVariable(:inflow2, TruncatedNormal(60,20,(0,120)), 1, 2),
        InflowVariable(:inflow3, TruncatedNormal(60,20,(0,120)), 1, 3)
    ]
)

hydros = [Hydro(1, 100, 0, 300, 100)]
thermals = [
    Thermal(1,250,10),
    Thermal(2,750,5),
    Thermal(3,1750,5)
]

loads = Dict(i => 70 for i in 1:3)

hydrotoy = HydroDispatchProblem(3, hydros, thermals, loads, inflow_variables, cuts)

vars = inflow_variables[1]
ldr = LDRModel(hydrotoy, 3, [SumBreakpoints(vars, 2)])
sddp = SDDPModel(hydrotoy, 100, 1000, OutOfSampleSimulationScheme(1000), [TimeLimit(60)], Expectation())

using HiGHS
optimizer = Builder.MOIOptimizer(HiGHS.Optimizer)
ldr_instance = Builder.builder(ldr, optimizer)
sddp_instance = Builder.builder(sddp, optimizer)
Builder.run_instance(ldr_instance)
Builder.run_instance(sddp_instance)
println(ldr_instance.results)
println(sddp_instance.results)
