using Pkg
Pkg.activate("..")

# comparisons_creator.jl includes models.jl, results.jl and comparisons.jl itself
include("../modules.jl")
using .Modules
include("../comparisons_creator.jl")

using .Comparisons:
    RecordSubject, ValueSubject, CollectionSubject, SingleComparison, SeriesComparison,
    Identity, ToString, Truncate, transform
using .ComparisonCreator
using .Models:
    LDRModel, SDDPModel, SumBreakpoints, Expectation, CVaR,
    IterationLimit, TimeLimit, BoundStalling, LDRStoppingRule, StoppingRule,
    InSampleSimulationScheme, OutOfSampleSimulationScheme
using .Results:
    LDRTimeResults, SDDPTimeResults, LDRObjectiveResults, SDDPObjectiveResults,
    LDRTerminationResults, SDDPTerminationResults
using .Problem:
    HydroDispatchProblem, Hydro, Thermal, InflowVariable, TruncatedNormal, FCFCutsApproximation

const CC = ComparisonCreator

# ---------------------------------------------------------------------------------------------
# Scope
#   comparisons.jl         : the transformations only
#   comparisons_creator.jl : the model subjects, and the functions that build the comparisons.
#                            The small subject creators (time, bounds, termination) are exercised
#                            through the comparisons that use them
# Run one group with   TEST_FILTER=^series julia comparisons_test.jl
# ---------------------------------------------------------------------------------------------

const RESULTS = Tuple{String,Bool,String}[]
const TEST_FILTER = Regex(get(ENV, "TEST_FILTER", "."))

function run_test(f::Function)
    name = String(nameof(f))
    occursin(TEST_FILTER, name) || return
    t = @elapsed try
        f()
        push!(RESULTS, (name, true, ""))
    catch e
        msg = e isa AssertionError ? "assertion failed: " * string(e.msg) : sprint(showerror, e)
        push!(RESULTS, (name, false, first(msg, 400)))
    end
    ok = RESULTS[end][2]
    println(rpad(ok ? "  PASS  " : "  FAIL  ", 8), name, "  (", round(t, digits = 1), " s)")
    ok || println("        ", RESULTS[end][3])
end

function print_summary()
    failed = filter(r -> !r[2], RESULTS)
    println("\n", length(RESULTS) - length(failed), " passed, ", length(failed), " failed")
    for r in failed
        println("  - ", r[1])
    end
    return isempty(failed)
end

# true if f() throws an exception of type `kind`
function throws(f, kind = Exception)
    try
        f()
    catch e
        return e isa kind
    end
    return false
end

# ---------------------------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------------------------

function make_problem(; stages = 3)
    inflows = Union{Nothing,InflowVariable}[
        InflowVariable(:inflow1, TruncatedNormal(60, 0, (60, 60)), 1, 1);
        [InflowVariable(Symbol("inflow$s"), TruncatedNormal(60, 20, (0, 120)), 1, s) for s in 2:stages]
    ]
    return HydroDispatchProblem(
        stages,
        [Hydro(1, 100, 0, 300, 100)],
        [Thermal(1, 250, 10), Thermal(2, 750, 5), Thermal(3, 1750, 5)],
        Dict(s => 70.0 for s in 1:stages),
        Dict(1 => inflows),
        FCFCutsApproximation(
            reshape([-300, -600, -1200, -2500, -7800], 5, 1),
            [75000, 135000, 210000, 310000, 390000]
        )
    )
end

const LDR_TIME = LDRTimeResults(12.5)
const SDDP_TIME = SDDPTimeResults(1.5, 0.25)
const LDR_OBJECTIVE = LDRObjectiveResults(119250.12345, 90500.98765)
const SDDP_OBJECTIVE = SDDPObjectiveResults(95500.55555, 94728.45918, 1736.03)
const LDR_TERMINATION = LDRTerminationResults(:OPTIMAL)
const SDDP_TERMINATION = SDDPTerminationResults(:iteration_limit)

subject_names(comparison) = [s.name for s in comparison.subjects]

# =============================================================================================
# comparisons.jl: transformations
# =============================================================================================

function to_string_transform_converts_any_value()
    @assert transform(3.14159, ToString()) == "3.14159"
    @assert transform(5, ToString()) == "5"
    @assert transform(:optimal, ToString()) == "optimal"
    @assert transform([1, 2], ToString()) == "[1, 2]"
    @assert transform((1.5, 2.5), ToString()) == "(1.5, 2.5)"
    @assert transform("text", ToString()) == "text"
end

function truncate_cuts_decimals_without_rounding()
    @assert transform(3.14159, Truncate(2)) == 3.14
    @assert transform(2.999, Truncate(2)) == 2.99        # rounding would give 3.0
    @assert transform(0.999, Truncate(2)) == 0.99
    @assert transform(1.23456, Truncate(3)) == 1.234
    @assert transform(3.99, Truncate(0)) == 3.0
    @assert transform(1234567.891, Truncate(2)) == 1234567.89
end

function truncate_goes_towards_zero_for_negative_numbers()
    @assert transform(-3.14159, Truncate(2)) == -3.14
    @assert transform(-2.999, Truncate(2)) == -2.99
    @assert transform(-0.001, Truncate(2)) == 0.0
end

function truncate_accepts_integers()
    @assert transform(5, Truncate(2)) == 5
    @assert transform(-7, Truncate(0)) == -7
end

function truncate_keeps_nan_and_infinity()
    # a bound that LDR could not prove is NaN, and must not break the comparison
    @assert isnan(transform(NaN, Truncate(2)))
    @assert transform(Inf, Truncate(2)) == Inf
    @assert transform(-Inf, Truncate(2)) == -Inf
end

function truncate_applies_to_each_element_of_a_vector()
    result = transform([1.234, 5.678, -9.999], Truncate(2))
    @assert result isa AbstractVector
    @assert result == [1.23, 5.67, -9.99]
    @assert transform([1, 2, 3], Truncate(2)) == [1, 2, 3]
    @assert transform(Union{Float64,Int}[1.234, 5], Truncate(2)) == [1.23, 5]
    @assert isempty(transform(Float64[], Truncate(2)))
    @assert transform([NaN, 1.234], Truncate(2))[2] == 1.23
end

function truncate_applies_to_each_element_of_a_tuple_of_any_length()
    # the bounds of a comparison are (upper, lower)
    result = transform((119250.12345, 90500.98765), Truncate(2))
    @assert result isa Tuple
    @assert result == (119250.12, 90500.98)
    @assert transform((1.234,), Truncate(2)) == (1.23,)
    @assert transform((1.234, 5.678, 9.1011), Truncate(1)) == (1.2, 5.6, 9.1)
    @assert transform((1.234, 5), Truncate(2)) == (1.23, 5)
end

function identity_transform_returns_the_value_unchanged()
    @assert transform(3.14159, Identity()) == 3.14159
    @assert transform("abc", Identity()) == "abc"
    @assert transform((1.5, 2.5), Identity()) == (1.5, 2.5)
    @assert transform(:symbol, Identity()) === :symbol
    record = Dict(:a => "1")
    @assert transform(record, Identity()) === record
end

function transformations_do_not_modify_their_input()
    vector = [1.234, 5.678]
    tuple = (1.234, 5.678)
    transform(vector, Truncate(2))
    transform(tuple, Truncate(2))
    transform(vector, ToString())
    @assert vector == [1.234, 5.678]
    @assert tuple == (1.234, 5.678)
end

function transform_of_a_value_subject_transforms_its_value()
    subject = ValueSubject(:upper, 119250.12345)
    @assert transform(subject, Truncate(2)) == 119250.12
    @assert transform(subject, ToString()) == "119250.12345"
    # Identity gives back the raw value, not the subject
    @assert transform(subject, Identity()) == 119250.12345
    @assert !(transform(subject, Identity()) isa ValueSubject)
    @assert transform(ValueSubject(:status, :OPTIMAL), ToString()) == "OPTIMAL"
    @assert isnan(transform(ValueSubject(:dual, NaN), Truncate(2)))
    @assert subject.value == 119250.12345           # the subject is not modified
end

function transform_of_a_collection_subject_transforms_every_value()
    subject = CollectionSubject(:bounds, Dict(:upper => 119250.12345, :lower => 90500.98765))

    truncated = transform(subject, Truncate(2))
    @assert truncated isa Dict{Symbol, Any}
    @assert truncated == Dict(:upper => 119250.12, :lower => 90500.98)

    strings = transform(subject, ToString())
    @assert strings == Dict(:upper => "119250.12345", :lower => "90500.98765")

    # a value that was not proven stays NaN and does not affect the others
    with_nan = transform(CollectionSubject(:bounds, Dict(:upper => 1.234, :lower => NaN)), Truncate(2))
    @assert with_nan[:upper] == 1.23 && isnan(with_nan[:lower])

    # nothing is modified, and a new Dict is built
    @assert subject.values == Dict(:upper => 119250.12345, :lower => 90500.98765)
    @assert truncated !== subject.values
end

function identity_on_a_collection_subject_returns_its_values()
    values = Dict{Symbol, Any}(:upper => 1.5, :lower => 0.5)
    subject = CollectionSubject(:bounds, values)
    @assert transform(subject, Identity()) == values
    @assert transform(subject, Identity()) === subject.values
end

# =============================================================================================
# comparisons_creator.jl: model subjects
# =============================================================================================

function string_representation_of_the_model_parts()
    s = CC.string_representation
    @assert s(10) == "10" && s(2.5) == "2.5" && s(:a) == "a" && s("x") == "x" && s(true) == "true"

    variables = make_problem().inflow_variables[1]
    @assert s(SumBreakpoints([variables[2], variables[3]], 4)) == "SumBreakpoints com 4 breakpoints"

    @assert occursin("10", s(IterationLimit(10))) && occursin("IterationLimit", s(IterationLimit(10)))
    @assert occursin("2.5", s(TimeLimit(2.5))) && occursin("TimeLimit", s(TimeLimit(2.5)))
    bound = s(BoundStalling(3; atol = 0.1, rtol = 0.2))
    @assert occursin("BoundStalling", bound) && occursin("3", bound)
    @assert occursin("atol=0.1", bound) && occursin("rtol=0.2", bound)
    rule = s(LDRStoppingRule(145253.1, 94487.3, 1.0e-6, 0.08, 2.0))
    @assert occursin("145253.1", rule) && occursin("94487.3", rule)
    @assert occursin("1.0e-6", rule) && occursin("2.0", rule) && occursin("0.08", rule)

    @assert s(Expectation()) == "Risco neutro"
    @assert s(CVaR(0.3, 0.5)) == "CVaR: α=0.3, λ=0.5"
    @assert s(InSampleSimulationScheme()) == "Simulação in-sample"
    @assert s(OutOfSampleSimulationScheme(7)) == "Simulação out-of-sample: 7 amostras"
end

function string_representation_of_the_problem()
    problem = make_problem(stages = 4)
    @assert CC.string_representation(problem.future_cost_function) == "5 cortes"
    text = CC.string_representation(problem)
    @assert occursin("HydroDispatchProblem", text)
    @assert occursin("4 estágios", text)
    @assert occursin(r"1 hidrel", text)     # one hydro
    @assert occursin(r"3 termel", text)     # three thermals
    @assert occursin("5 cortes", text)
    # counts are separated from the words
    @assert !occursin(r"\dhidrel", text) && !occursin(r"\dtermel", text)
end

function string_representation_of_a_list_joins_its_elements()
    rules = StoppingRule[IterationLimit(10), TimeLimit(2.0)]
    text = CC.string_representation(rules)
    @assert occursin("IterationLimit", text) && occursin("10", text)
    @assert occursin("TimeLimit", text) && occursin("2.0", text)
    @assert findfirst("IterationLimit", text).start < findfirst("TimeLimit", text).start
    @assert CC.string_representation(StoppingRule[]) == ""
end

function get_field_values_has_one_string_per_field_of_each_model()
    problem = make_problem()
    ldr = LDRModel(problem, 2, [SumBreakpoints([problem.inflow_variables[1][2]], 3)])
    sddp = SDDPModel(problem, 5, 10, InSampleSimulationScheme(), StoppingRule[IterationLimit(10)], Expectation())

    ldr_values = CC.get_field_values(ldr)
    @assert Set(keys(ldr_values)) == Set([:problem, :simple_breakpoints_count, :combinatorial_breakpoints])
    sddp_values = CC.get_field_values(sddp)
    @assert Set(keys(sddp_values)) == Set([
        :problem, :forward_branchings_count, :simulation_count,
        :simulation_scheme, :stopping_rules, :risk_measure
    ])
    @assert all(v -> v isa String, values(ldr_values))
    @assert all(v -> v isa String, values(sddp_values))
end

function create_model_subject_for_an_ldr_model()
    problem = make_problem(stages = 3)
    variables = problem.inflow_variables[1]
    model = LDRModel(problem, 2, [SumBreakpoints([variables[2], variables[3]], 4), SumBreakpoints([variables[3]], 1)])
    subject = CC.create_model_subject(model)

    @assert subject isa RecordSubject
    @assert subject.name == :ldr_model
    fields = subject.field_values
    @assert fields[:simple_breakpoints_count] == "2"
    @assert fields[:combinatorial_breakpoints] == "SumBreakpoints com 4 breakpoints; SumBreakpoints com 1 breakpoints"
    @assert occursin("3 estágios", fields[:problem])
end

function create_model_subject_for_an_ldr_model_without_combinations()
    model = LDRModel(make_problem(), 0, SumBreakpoints[])
    subject = CC.create_model_subject(model)
    @assert subject.name == :ldr_model
    @assert subject.field_values[:simple_breakpoints_count] == "0"
    @assert subject.field_values[:combinatorial_breakpoints] == ""
end

function create_model_subject_for_an_sddp_model()
    problem = make_problem(stages = 6)
    model = SDDPModel(
        problem, 100, 10000, OutOfSampleSimulationScheme(7),
        StoppingRule[IterationLimit(10), TimeLimit(2.0)], CVaR(0.3, 0.5)
    )
    subject = CC.create_model_subject(model)

    @assert subject isa RecordSubject
    @assert subject.name == :sddp_model
    fields = subject.field_values
    @assert fields[:forward_branchings_count] == "100"
    @assert fields[:simulation_count] == "10000"
    @assert fields[:simulation_scheme] == "Simulação out-of-sample: 7 amostras"
    @assert fields[:risk_measure] == "CVaR: α=0.3, λ=0.5"
    @assert occursin("IterationLimit", fields[:stopping_rules]) && occursin("TimeLimit", fields[:stopping_rules])
    @assert occursin("6 estágios", fields[:problem])
end

function create_model_subject_for_an_sddp_model_with_default_choices()
    model = SDDPModel(make_problem(), 5, 10, InSampleSimulationScheme(), StoppingRule[IterationLimit(10)], Expectation())
    fields = CC.create_model_subject(model).field_values
    @assert fields[:simulation_scheme] == "Simulação in-sample"
    @assert fields[:risk_measure] == "Risco neutro"
end

function models_profile_comparison_keeps_the_order_of_the_models()
    problem = make_problem()
    ldr = LDRModel(problem, 2, SumBreakpoints[])
    sddp = SDDPModel(problem, 5, 10, InSampleSimulationScheme(), StoppingRule[IterationLimit(10)], Expectation())
    comparison = CC.create_models_profile_single_comparison([ldr, sddp, ldr])

    @assert comparison isa SingleComparison
    @assert comparison.name == :models_profile_comparison
    @assert comparison.transform isa Identity
    @assert subject_names(comparison) == [:ldr_model, :sddp_model, :ldr_model]
    @assert all(s -> s isa RecordSubject, comparison.subjects)
    @assert comparison.subjects[1].field_values[:simple_breakpoints_count] == "2"

    @assert isempty(CC.create_models_profile_single_comparison(LDRModel[]).subjects)
end

# =============================================================================================
# comparisons_creator.jl: single comparisons
# =============================================================================================

function termination_single_comparison()
    comparison = CC.create_termination_single_comparison([LDR_TERMINATION, SDDP_TERMINATION])
    @assert comparison isa SingleComparison
    @assert comparison.name == :termination_results_comparison
    @assert comparison.subjects_category isa Symbol
    @assert comparison.transform isa ToString
    @assert subject_names(comparison) == [:ldr_termination, :sddp_termination]
    @assert all(s -> s isa ValueSubject, comparison.subjects)
    @assert comparison.subjects[1].value == :OPTIMAL
    @assert comparison.subjects[2].value == :iteration_limit
    @assert [transform(s, comparison.transform) for s in comparison.subjects] == ["OPTIMAL", "iteration_limit"]
end

function total_time_single_comparison()
    comparison = CC.create_total_time_single_comparison([LDR_TIME, SDDP_TIME])
    @assert comparison isa SingleComparison
    @assert comparison.name == :total_time_comparison
    @assert comparison.subjects_category isa Symbol
    @assert comparison.transform isa ToString
    @assert subject_names(comparison) == [:ldr_total_time, :sddp_total_time]
    @assert comparison.subjects[1].value == 12.5
    # SDDP: training plus simulation
    @assert comparison.subjects[2].value == 1.75
    @assert transform(comparison.subjects[2], comparison.transform) == "1.75"
end

function upper_bound_single_comparison()
    comparison = CC.create_upper_bound_single_comparison([LDR_OBJECTIVE, SDDP_OBJECTIVE])
    @assert comparison isa SingleComparison
    @assert comparison.name == :upper_bound_comparison
    @assert comparison.subjects_category isa Symbol
    @assert comparison.transform isa Truncate && comparison.transform.decimal_places == 2
    @assert subject_names(comparison) == [:ldr_upper_bound, :sddp_upper_bound]
    # LDR: primal objective, SDDP: upper bound
    @assert comparison.subjects[1].value == 119250.12345
    @assert comparison.subjects[2].value == 95500.55555
    @assert [transform(s, comparison.transform) for s in comparison.subjects] == [119250.12, 95500.55]
end

function lower_bound_single_comparison()
    comparison = CC.create_lower_bound_single_comparison([LDR_OBJECTIVE, SDDP_OBJECTIVE])
    @assert comparison isa SingleComparison
    @assert comparison.name == :lower_bound_comparison
    @assert comparison.subjects_category isa Symbol
    @assert comparison.transform isa Truncate && comparison.transform.decimal_places == 2
    @assert subject_names(comparison) == [:ldr_lower_bound, :sddp_lower_bound]
    # LDR: dual objective, SDDP: lower bound
    @assert comparison.subjects[1].value == 90500.98765
    @assert comparison.subjects[2].value == 94728.45918
    @assert [transform(s, comparison.transform) for s in comparison.subjects] == [90500.98, 94728.45]
end

function bounds_single_comparison()
    comparison = CC.create_bounds_single_comparison([LDR_OBJECTIVE, SDDP_OBJECTIVE])
    @assert comparison isa SingleComparison
    @assert comparison.name == :bounds_comparison
    @assert comparison.subjects_category isa Symbol
    @assert comparison.transform isa Truncate && comparison.transform.decimal_places == 2
    @assert subject_names(comparison) == [:ldr_bounds, :sddp_bounds]
    @assert all(s -> s isa CollectionSubject, comparison.subjects)
    # keys :upper and :lower
    @assert comparison.subjects[1].values == Dict(:upper => 119250.12345, :lower => 90500.98765)
    @assert comparison.subjects[2].values == Dict(:upper => 95500.55555, :lower => 94728.45918)
    # and the comparison's own transformation applies to them
    @assert transform(comparison.subjects[1], comparison.transform) == Dict(:upper => 119250.12, :lower => 90500.98)
    @assert transform(comparison.subjects[2], comparison.transform) == Dict(:upper => 95500.55, :lower => 94728.45)
end

function bounds_single_comparison_with_a_missing_bound()
    nan_dual = LDRObjectiveResults(119250.12345, NaN)
    comparison = CC.create_bounds_single_comparison([nan_dual])
    bounds = transform(comparison.subjects[1], comparison.transform)
    @assert bounds[:upper] == 119250.12
    @assert isnan(bounds[:lower])
end

function single_comparisons_keep_the_order_and_count_of_the_results()
    results = [SDDP_OBJECTIVE, LDR_OBJECTIVE, SDDP_OBJECTIVE]
    comparison = CC.create_upper_bound_single_comparison(results)
    @assert subject_names(comparison) == [:sddp_upper_bound, :ldr_upper_bound, :sddp_upper_bound]
    @assert length(comparison.subjects) == 3

    for create in (
        CC.create_termination_single_comparison,
        CC.create_total_time_single_comparison,
        CC.create_upper_bound_single_comparison,
        CC.create_lower_bound_single_comparison,
        CC.create_bounds_single_comparison
    )
        empty = create === CC.create_termination_single_comparison ? LDRTerminationResults[] :
                create === CC.create_total_time_single_comparison ? LDRTimeResults[] :
                LDRObjectiveResults[]
        @assert isempty(create(empty).subjects)
    end
end

# =============================================================================================
# comparisons_creator.jl: series comparisons
# =============================================================================================

function check_series_shape(comparison, name, identifiers, category, transform_type)
    @assert comparison isa SeriesComparison
    @assert comparison.name == name
    @assert comparison.subjects_category isa Symbol
    @assert comparison.identifiers == identifiers
    @assert comparison.identifiers_category == category
    @assert comparison.transform isa transform_type
    @assert Set(keys(comparison.subjects)) == Set(identifiers)
end

function termination_series_comparison()
    results = Dict(
        :stages_3 => [LDR_TERMINATION, SDDP_TERMINATION],
        :stages_6 => [LDRTerminationResults(:TIME_LIMIT), SDDPTerminationResults(:bound_stalling)]
    )
    comparison = CC.create_termination_series_comparison(results, [:stages_3, :stages_6], :stages)
    check_series_shape(comparison, :termination_results_by_stages_comparison, [:stages_3, :stages_6], :stages, ToString)

    @assert [s.name for s in comparison.subjects[:stages_3]] == [:ldr_termination, :sddp_termination]
    @assert [s.value for s in comparison.subjects[:stages_6]] == [:TIME_LIMIT, :bound_stalling]
    @assert [transform(s, comparison.transform) for s in comparison.subjects[:stages_3]] == ["OPTIMAL", "iteration_limit"]
    @assert all(s -> s isa ValueSubject, vcat(values(comparison.subjects)...))
end

function total_time_series_comparison()
    results = Dict(:a => [LDR_TIME, SDDP_TIME], :b => [LDRTimeResults(3.0), SDDPTimeResults(2.0, 1.0)])
    comparison = CC.create_total_time_series_comparison(results, [:a, :b], :breakpoints)
    check_series_shape(comparison, :total_time_by_breakpoints_comparison, [:a, :b], :breakpoints, ToString)

    @assert [s.name for s in comparison.subjects[:a]] == [:ldr_total_time, :sddp_total_time]
    @assert [s.value for s in comparison.subjects[:a]] == [12.5, 1.75]
    @assert [s.value for s in comparison.subjects[:b]] == [3.0, 3.0]
end

function upper_bound_series_comparison()
    results = Dict(:a => [LDR_OBJECTIVE, SDDP_OBJECTIVE], :b => [LDRObjectiveResults(2.0, 1.0)])
    comparison = CC.create_upper_bound_series_comparison(results, [:a, :b], :stages)
    check_series_shape(comparison, :upper_bound_by_stages_comparison, [:a, :b], :stages, Truncate)
    @assert comparison.transform.decimal_places == 2

    @assert [s.name for s in comparison.subjects[:a]] == [:ldr_upper_bound, :sddp_upper_bound]
    @assert [s.value for s in comparison.subjects[:a]] == [119250.12345, 95500.55555]
    @assert [s.value for s in comparison.subjects[:b]] == [2.0]
end

function lower_bound_series_comparison()
    results = Dict(:a => [LDR_OBJECTIVE, SDDP_OBJECTIVE], :b => [LDRObjectiveResults(2.0, 1.0)])
    comparison = CC.create_lower_bound_series_comparison(results, [:a, :b], :stages)
    check_series_shape(comparison, :lower_bound_by_stages_comparison, [:a, :b], :stages, Truncate)
    @assert comparison.transform.decimal_places == 2

    @assert [s.name for s in comparison.subjects[:a]] == [:ldr_lower_bound, :sddp_lower_bound]
    @assert [s.value for s in comparison.subjects[:a]] == [90500.98765, 94728.45918]
    @assert [s.value for s in comparison.subjects[:b]] == [1.0]
end

function bounds_series_comparison()
    results = Dict(:a => [LDR_OBJECTIVE, SDDP_OBJECTIVE], :b => [LDRObjectiveResults(2.0, 1.0)])
    comparison = CC.create_bounds_series_comparison(results, [:a, :b], :stages)
    check_series_shape(comparison, :bounds_by_stages_comparison, [:a, :b], :stages, Truncate)
    @assert comparison.transform.decimal_places == 2

    @assert [s.name for s in comparison.subjects[:a]] == [:ldr_bounds, :sddp_bounds]
    @assert all(s -> s isa CollectionSubject, vcat(values(comparison.subjects)...))
    @assert comparison.subjects[:a][1].values == Dict(:upper => 119250.12345, :lower => 90500.98765)
    @assert comparison.subjects[:b][1].values == Dict(:upper => 2.0, :lower => 1.0)
    @assert transform(comparison.subjects[:a][2], comparison.transform) == Dict(:upper => 95500.55, :lower => 94728.45)
end

function series_comparisons_only_use_the_requested_identifiers()
    results = Dict(:a => [LDR_OBJECTIVE], :b => [LDR_OBJECTIVE], :c => [LDR_OBJECTIVE])
    comparison = CC.create_upper_bound_series_comparison(results, [:c, :a], :stages)
    @assert Set(keys(comparison.subjects)) == Set([:a, :c])
    # the identifiers keep the order that was asked for (it is the order of the series)
    @assert comparison.identifiers == [:c, :a]
end

function series_comparisons_fail_for_an_unknown_identifier()
    results = Dict(:a => [LDR_OBJECTIVE])
    @assert throws(() -> CC.create_upper_bound_series_comparison(results, [:a, :missing], :stages), KeyError)
    @assert throws(() -> CC.create_total_time_series_comparison(Dict(:a => [LDR_TIME]), [:missing], :stages), KeyError)
end

function series_comparison_name_follows_the_category()
    results = Dict(:a => [LDR_OBJECTIVE])
    @assert CC.create_upper_bound_series_comparison(results, [:a], :stages).name == :upper_bound_by_stages_comparison
    @assert CC.create_upper_bound_series_comparison(results, [:a], :simple_breakpoints).name == :upper_bound_by_simple_breakpoints_comparison
    @assert CC.create_bounds_series_comparison(results, [:a], :sum_breakpoints).name == :bounds_by_sum_breakpoints_comparison
end

# =============================================================================================
# Run everything
# =============================================================================================

println("\n== comparisons.jl: transformations")
run_test(to_string_transform_converts_any_value)
run_test(truncate_cuts_decimals_without_rounding)
run_test(truncate_goes_towards_zero_for_negative_numbers)
run_test(truncate_accepts_integers)
run_test(truncate_keeps_nan_and_infinity)
run_test(truncate_applies_to_each_element_of_a_vector)
run_test(truncate_applies_to_each_element_of_a_tuple_of_any_length)
run_test(identity_transform_returns_the_value_unchanged)
run_test(transformations_do_not_modify_their_input)
run_test(transform_of_a_value_subject_transforms_its_value)
run_test(transform_of_a_collection_subject_transforms_every_value)
run_test(identity_on_a_collection_subject_returns_its_values)

println("\n== comparisons_creator.jl: model subjects")
run_test(string_representation_of_the_model_parts)
run_test(string_representation_of_the_problem)
run_test(string_representation_of_a_list_joins_its_elements)
run_test(get_field_values_has_one_string_per_field_of_each_model)
run_test(create_model_subject_for_an_ldr_model)
run_test(create_model_subject_for_an_ldr_model_without_combinations)
run_test(create_model_subject_for_an_sddp_model)
run_test(create_model_subject_for_an_sddp_model_with_default_choices)
run_test(models_profile_comparison_keeps_the_order_of_the_models)

println("\n== comparisons_creator.jl: single comparisons")
run_test(termination_single_comparison)
run_test(total_time_single_comparison)
run_test(upper_bound_single_comparison)
run_test(lower_bound_single_comparison)
run_test(bounds_single_comparison)
run_test(bounds_single_comparison_with_a_missing_bound)
run_test(single_comparisons_keep_the_order_and_count_of_the_results)

println("\n== comparisons_creator.jl: series comparisons")
run_test(termination_series_comparison)
run_test(total_time_series_comparison)
run_test(upper_bound_series_comparison)
run_test(lower_bound_series_comparison)
run_test(bounds_series_comparison)
run_test(series_comparisons_only_use_the_requested_identifiers)
run_test(series_comparisons_fail_for_an_unknown_identifier)
run_test(series_comparison_name_follows_the_category)

all_passed = print_summary()
get(ENV, "TEST_NOEXIT", "") == "" && exit(all_passed ? 0 : 1)
