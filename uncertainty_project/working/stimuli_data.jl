# One-time setup for a standalone copy of this file:
# import Pkg; Pkg.add(["MAT", "OpenScienceFramework"])
using MAT
using OpenScienceFramework

const task_osf_dict = Dict(
    "P3" => "etdkz",
    "N2pc" => "yefrq",
    "N170" => "pfde9",
    "MMN" => "5q4xs",
)

const ERPCORE_CACHE_DIR = get(
    ENV,
    "ERPCORE_CACHE_DIR",
    isdir("/scratch/users/mikheev") ?
        "/scratch/users/mikheev/erpcore" :
        joinpath(@__DIR__, "data", "erpcore"),
)

function load_erp(subj, task; cache_dir=ERPCORE_CACHE_DIR)
    haskey(task_osf_dict, task) ||
        throw(ArgumentError("Unknown task $(repr(task)); choose one of $(join(keys(task_osf_dict), ", "))."))

    mkpath(cache_dir)
    local_name = joinpath(cache_dir, "erpcore_$(subj)_$(task).erp")
    isfile(local_name) && return MAT.matread(local_name)["ERP"]

    osf_dataset = task_osf_dict[task]
    osf_proj = OSF.project(OSF.Client(), osf_dataset)

    ix = findfirst(occursin.("All Data and Scripts", basename.(readdir(osf_proj))))
    data_dir = readdir(osf_proj)[ix]
    osf_task_subj_folder = joinpath(data_dir, string(subj))

    fn = readdir(osf_task_subj_folder)

    if !isfile(local_name)
        cp(fn[occursin.("erp_ar.erp", basename.(fn))][1], local_name)
    end

    MAT.matread(local_name)["ERP"]
end
#= 

function df_from_cached_erps(task; timepoint=92, condition=1,
    cache_dir="/scratch/users/mikheev/erpcore")

    files = readdir(cache_dir; join=true)
    pat = Regex("^erpcore_(\\d+)_$(task)\\.erp")

    task_files = filter(f -> occursin(pat, basename(f)), files)

    parsed = [
        (
            subject = parse(Int, match(pat, basename(f)).captures[1]),
            file = f,
        )
        for f in task_files
    ]

    sort!(parsed, by = x -> x.subject)

    dfs = DataFrame[]

    for p in parsed
        println("subject $(p.subject) ← $(basename(p.file))")
        erp = MAT.matread(p.file)["ERP"]
        vec_est = erp["bindata"][1:end-7, timepoint, condition]

        push!(dfs, DataFrame(
            estimate = vec_est,
            channel = 1:length(vec_est),
            subject = string(p.subject),
        ))
    end

    vcat(dfs...)
end
 =#


 function load_erp_subject(
    task;
    subject,
    timepoint=92,
    condition=1,
    cache_dir=ERPCORE_CACHE_DIR,
)
    erp = load_erp(subject, task; cache_dir)

    if condition == 3
        vec_est = erp["bindata"][1:end-7, timepoint, 1] .- erp["bindata"][1:end-7, timepoint, 2]
        # SE of a difference wave (deviant - standard, independent trials).
        # Fixed 2026-11-30: before, this was se1 - se2. The correct SE is
        # ~2.4-3.5x larger with a moderately different spatial pattern. The MMN
        # survey stimuli that participants saw were generated with se1 - se2;
        # see debug/illustrations/illustrate_mmn_se_formula.jl and
        # figures/known_issues/MMN_1_se_formula.png.
        #
        # DO NOT use MMN results computed with this corrected SE (SE, |t|,
        # region scores, figures, pdf_reports) to analyse the current survey.
        # Participants saw stimuli based on se1 - se2; the survey's own stored
        # stimuli, scores and exported results are the reference for that study.
        se1 = erp["binerror"][1:end-7, timepoint, 1]
        se2 = erp["binerror"][1:end-7, timepoint, 2]
        vec_se  = sqrt.(se1 .^ 2 .+ se2 .^ 2)
    else
        vec_est = erp["bindata"][1:end-7, timepoint, condition]
        vec_se  = erp["binerror"][1:end-7, timepoint, condition]
    end

    vec_t  = abs.(vec_est ./ vec_se)
    labels = vec(erp["chanlocs"]["labels"][1:end-7])

    return DataFrame(
        estimate = vec_est,
        se = vec_se,
        abs_t = vec_t,
        labels = labels,
        channels = 1:length(vec_est),
        subject = fill(string(subject), length(vec_est)),
        task = fill(string(task), length(vec_est)),
        condition = fill(condition, length(vec_est)),
        timepoint = fill(timepoint, length(vec_est)),
    )
end

function load_erp_subject_or_nothing(
    task;
    subject,
    timepoint=92,
    condition=1,
    cache_dir=ERPCORE_CACHE_DIR,
)
    try
        load_erp_subject(
            task;
            subject = subject,
            timepoint = timepoint,
            condition = condition,
            cache_dir = cache_dir,
        )
    catch err
        msg = sprint(showerror, err)
        if occursin("does not exist", msg)
            println("skipped: erpcore_$(subject)_$(task).erp")
            return nothing
        end
        rethrow()
    end
end
# MMN
function plot_erp_subject_grid(
    subjects;
    timepoint=96,
    task="MMN",
    condition=3,
    figure_size=(850, 760),
)
    f = Figure(size = figure_size)

    gl_est = f[1, 1] = GridLayout()
    gl_se  = f[1, 2] = GridLayout()
    gl_biv = f[1, 3] = GridLayout()

    for (row, subj) in enumerate(subjects)
        df = load_erp_subject(task; subject=subj, timepoint=timepoint, condition=condition)

        est_axis = row == 1 ?
            (; title = "Mean", xlabel = "subj $subj", titlesize = 18) :
            (; xlabel = "subj $subj")

        se_axis = row == 1 ?
            (; title = "SE", xlabel = "subj $subj", titlesize = 18) :
            (; xlabel = "subj $subj")

        plot_topoplot!(gl_est[row, 1], df.estimate;
            labels = df.labels,
            visual = (; colormap = Reverse(:RdYlBu)),
            axis = est_axis,
            colorbar = (; label = "", position = :bottom, vertical = false, width = 125)
        )

        plot_topoplot!(gl_se[row, 1], df.se;
            labels = df.labels,
            visual = (; colormap = :viridis),
            axis = se_axis,
            colorbar = (; label = "", position = :bottom, vertical = false, width = 125)
        )

        plot_bivariate_corner!(gl_biv[row, 1], df.estimate, df.se;
            labels = df.labels,
            uncert_label = "SE"
        )
    end

    rowgap!(gl_biv, -80)

    return f
end
#= 
plot_erp_subject_grid(
    [20, 25, 26]; timepoint=96, task="MMN",
    condition=3, figure_size=(850, 760),
)

plot_erp_subject_grid(
    [11, 12, 16]; timepoint=128, task="P3",
    condition=1, figure_size=(850, 760),
)

plot_erp_subject_grid(
    [26, 5, 12]; timepoint=105, task="N170",
    condition=2, figure_size=(850, 760),
)
 =#


task_configs_30 = [
    (task = "MMN", subjects = [1, 2, 9, 10, 11, 15, 16, 20, 25, 26], timepoint = 96, condition = 3),
    (task = "N170", subjects = [5, 6, 7, 12, 15, 16, 18, 24, 26, 27], timepoint = 105, condition = 2),
    (task = "P3", subjects = [1, 2, 4, 7, 8, 10, 12, 13, 16, 19], timepoint = 129, condition = 1),
]

task_configs_30_balanced = [
    (task = "MMN", subjects = [1, 2, 11, 15, 16, 19, 20, 26, 29, 30], timepoint = 96, condition = 3),
    (task = "N170", subjects = [6, 7, 8, 10, 12, 15, 16, 24, 26, 27], timepoint = 105, condition = 2),
    (task = "P3", subjects = [4, 7, 8, 10, 12, 13, 16, 19, 20, 24], timepoint = 129, condition = 1),
]


task_configs_all = [
    (task = "MMN", subjects = 1:30, timepoint = 96, condition = 3),
    (task = "N170", subjects = 1:30, timepoint = 105, condition = 2),
    (task = "P3", subjects = 1:30, timepoint = 129, condition = 1),
]
