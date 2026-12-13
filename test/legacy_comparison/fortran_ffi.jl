# Direct calls into the compiled legacy Fortran (run_geocarb.f90 / run_geocarb_supp.f90)
# with `ccall`, bypassing R. gfortran exports `subroutine run_geocarb` as the symbol
# `run_geocarb_`; every argument is passed by reference.

using Libdl
using GeocarbPrecalibration
using GeocarbPrecalibration: forcing_matrix

# x87 precision ---------------------------------------------------------------------
# Some builds of the Fortran do part of their maths in the x87 unit. With Rtools'
# gfortran on Windows, `exp`, `log` and `**` come from MinGW's runtime, linked
# statically, and run in x87 extended precision, so their last bits depend on the
# precision-control field of the caller's x87 control word. R runs with 0x037F (64-bit
# precision; MinGW-built programs and Linux set it); Julia on Windows runs with 0x027F
# (53-bit, the Windows x64 default). Called from Julia, such a DLL then gives slightly
# different numbers than `.Fortran` from R: in the 1000-sample comparison, 27,145 of
# 58,000 CO2 cells differed, by up to 1.3e-7 relative. The calls below therefore run
# with R's control word and restore the caller's afterwards. Where the caller already
# has 0x037F, or the Fortran uses no x87 code, this changes nothing.

"x87 control word that R runs the Fortran with (64-bit precision, all exceptions masked)."
const R_X87_CONTROL_WORD = 0x037f

@static if Sys.ARCH === :x86_64
    const _GET_X87_CW_IR = """
    define i16 @entry() #0 {
      %p = alloca i16, align 2
      call void asm sideeffect "fnstcw \$0", "=*m,~{dirflag},~{fpsr},~{flags}"(ptr elementtype(i16) %p)
      %v = load i16, ptr %p, align 2
      ret i16 %v
    }
    attributes #0 = { alwaysinline }
    """
    const _SET_X87_CW_IR = """
    define void @entry(i16 %v) #0 {
      %p = alloca i16, align 2
      store i16 %v, ptr %p, align 2
      call void asm sideeffect "fldcw \$0", "*m,~{dirflag},~{fpsr},~{flags}"(ptr elementtype(i16) %p)
      ret void
    }
    attributes #0 = { alwaysinline }
    """
    "The calling thread's x87 control word."
    x87_control_word() = Base.llvmcall((_GET_X87_CW_IR, "entry"), UInt16, Tuple{})
    "Set the calling thread's x87 control word."
    set_x87_control_word!(cw::UInt16) = Base.llvmcall((_SET_X87_CW_IR, "entry"), Cvoid, Tuple{UInt16}, cw)

    """
        with_r_x87(f)

    Call `f()` with the x87 control word R uses (`R_X87_CONTROL_WORD`) and
    restore the previous one afterwards. There is no yield point in between, so the task
    cannot move to another thread while the word is changed.
    """
    function with_r_x87(f)
        old = x87_control_word()
        set_x87_control_word!(R_X87_CONTROL_WORD)
        x87_control_word() == R_X87_CONTROL_WORD || error("could not set the x87 control word")
        try
            return f()
        finally
            set_x87_control_word!(old)
        end
    end
else
    with_r_x87(f) = f()     # no x87 unit
end

"""
    find_fortran_lib(dir, name) -> Union{String,Nothing}

Path of `name.so`, `name.dll` or `name.dylib` in `dir`, if any.
"""
function find_fortran_lib(dir::AbstractString, name::AbstractString)
    for ext in (".so", ".dll", ".dylib")
        f = joinpath(dir, name * ext)
        isfile(f) && return f
    end
    return nothing
end

"""
    fortran_symbol(path, sym) -> Ptr{Cvoid} or nothing

Open a shared library and look up a symbol; `nothing` (with a warning) if that fails,
for example because the gfortran runtime DLLs are not on the PATH.
"""
function fortran_symbol(path::AbstractString, sym::Symbol)
    try
        h = Libdl.dlopen(path)
        return Libdl.dlsym(h, sym)
    catch err
        @warn "could not load $sym from $path" exception = err
        return nothing
    end
end

"""
    fortran_run(fptr, p, f; iteration_threshold = 10) -> (co2, o2, temp)

Call `run_geocarb_` with the constants in `Matrix_56` order and the forcings as the
58 × 12 `Matrix_12` the Fortran expects, under R's x87 precision (see `with_r_x87`).
"""
function fortran_run(fptr::Ptr{Cvoid}, p::ConstantParams, f::TimeForcings; iteration_threshold::Integer=10)
    m56 = Float64.(parameter_vector(p))
    m12 = Float64.(forcing_matrix(f))
    age = copy(f.age)
    n = length(age)
    co2 = fill(-999.99, n)
    o2 = fill(-999.99, n)
    temp = fill(-999.99, n)
    with_r_x87() do
        return ccall(
            fptr,
            Cvoid,
            (
                Ptr{Float64},
                Ptr{Float64},
                Ptr{Float64},
                Ref{Int32},
                Ref{Int32},
                Ptr{Float64},
                Ptr{Float64},
                Ptr{Float64},
            ),
            m56,
            m12,
            age,
            Int32(n),
            Int32(iteration_threshold),
            co2,
            o2,
            temp,
        )
    end
    return co2, o2, temp
end

"""
    fortran_run_supp(fptr, p, f, beg, en, gym_fac, dT2X_fac; iteration_threshold = 10) -> (co2, o2, temp)

Call `run_geocarb_supp_` (supplemental experiments), under R's x87 precision.
"""
function fortran_run_supp(
    fptr::Ptr{Cvoid},
    p::ConstantParams,
    f::TimeForcings,
    beg::Real,
    en::Real,
    gym_fac::Real,
    dT2X_fac::Real;
    iteration_threshold::Integer=10,
)
    m56 = Float64.(parameter_vector(p))
    m12 = Float64.(forcing_matrix(f))
    age = copy(f.age)
    n = length(age)
    co2 = fill(-999.99, n)
    o2 = fill(-999.99, n)
    temp = fill(-999.99, n)
    with_r_x87() do
        return ccall(
            fptr,
            Cvoid,
            (
                Ptr{Float64},
                Ptr{Float64},
                Ref{Float64},
                Ref{Float64},
                Ref{Float64},
                Ref{Float64},
                Ptr{Float64},
                Ref{Int32},
                Ref{Int32},
                Ptr{Float64},
                Ptr{Float64},
                Ptr{Float64},
            ),
            m56,
            m12,
            Float64(beg),
            Float64(en),
            Float64(gym_fac),
            Float64(dT2X_fac),
            age,
            Int32(n),
            Int32(iteration_threshold),
            co2,
            o2,
            temp,
        )
    end
    return co2, o2, temp
end
