# SPDX-License-Identifier: MPL-2.0
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <j.d.a.jewell@open.ac.uk>
#
# Kripke core: finite Kripke models, a model checker for the basic modal
# language (box / diamond), frame-condition checks, and the bisimulation
# quotient.  Design: docs/kripke-store-design.adoc.
#
# Standard library only; no dependency on the rest of the server.  Not yet
# wired into serve.jl or KRL (see the design document, "Status").

module Kripke

export Formula, Top, Atom, Not, And, Or, Box, Dia, Implies, Bottom
export Model, KripkeError, FrameViolation
export sat, holds, nworlds, nedges
export is_reflexive, is_symmetric, is_transitive, is_serial, is_euclidean
export is_persistent, check_frame, FRAME_CONDITIONS
export bisimulation_classes, quotient

# ---------------------------------------------------------------------------
# Formulas
# ---------------------------------------------------------------------------

abstract type Formula end
struct Top <: Formula end
struct Atom <: Formula
    name::Symbol
end
struct Not <: Formula
    arg::Formula
end
struct And <: Formula
    left::Formula
    right::Formula
end
struct Or <: Formula
    left::Formula
    right::Formula
end
struct Box <: Formula
    arg::Formula
end
struct Dia <: Formula
    arg::Formula
end

Bottom() = Not(Top())
Implies(a::Formula, b::Formula) = Or(Not(a), b)

# ---------------------------------------------------------------------------
# Models
# ---------------------------------------------------------------------------

struct KripkeError <: Exception
    msg::String
end
Base.showerror(io::IO, e::KripkeError) = print(io, "KripkeError: ", e.msg)

struct FrameViolation <: Exception
    condition::Symbol
    witness::Tuple
end
Base.showerror(io::IO, e::FrameViolation) =
    print(io, "FrameViolation: ", e.condition, " fails at ", e.witness)

"""
    Model(n, edges, valuation)

A finite Kripke model with worlds `1:n`, accessibility `edges` (pairs
`(u, v)` meaning `u R v`) and `valuation` mapping each atom to the set of
worlds where it holds.  Construction fails loudly on an out-of-range world;
duplicate edges are collapsed.
"""
struct Model
    n::Int
    succ::Vector{Vector{Int}}          # sorted, deduplicated successor lists
    pred::Vector{Vector{Int}}          # the reverse index
    val::Dict{Symbol,BitVector}        # atom -> worlds

    function Model(n::Integer, edges, valuation)
        n >= 0 || throw(KripkeError("negative world count $n"))
        succ = [Int[] for _ in 1:n]
        pred = [Int[] for _ in 1:n]
        for (u, v) in edges
            (1 <= u <= n && 1 <= v <= n) ||
                throw(KripkeError("edge ($u, $v) leaves the world set 1:$n"))
            push!(succ[u], v)
        end
        for u in 1:n
            sort!(succ[u]); unique!(succ[u])
            for v in succ[u]
                push!(pred[v], u)
            end
        end
        val = Dict{Symbol,BitVector}()
        for (p, ws) in valuation
            bits = falses(n)
            for w in ws
                1 <= w <= n ||
                    throw(KripkeError("atom $p is valued at world $w outside 1:$n"))
                bits[w] = true
            end
            haskey(val, Symbol(p)) &&
                throw(KripkeError("atom $p is valued twice"))
            val[Symbol(p)] = bits
        end
        new(n, succ, pred, val)
    end
end

nworlds(m::Model) = m.n
nedges(m::Model) = sum(length, m.succ; init = 0)

# ---------------------------------------------------------------------------
# Model checking: bottom-up labelling, O(|phi| * (|W| + |R|))
# ---------------------------------------------------------------------------

"""
    sat(m, phi) -> BitVector

The extension of `phi`: bit `w` is set iff `m, w |= phi`.  An atom the model
has no valuation for is an error, never silently false.
"""
function sat(m::Model, phi::Formula)::BitVector
    _sat(m, phi, IdDict{Formula,BitVector}())
end

_sat(m::Model, ::Top, _) = trues(m.n)
function _sat(m::Model, f::Atom, _)
    haskey(m.val, f.name) ||
        throw(KripkeError("unknown atom $(f.name): the model has no valuation for it"))
    copy(m.val[f.name])
end
_sat(m::Model, f::Not, memo) = .!_memo(m, f.arg, memo)
_sat(m::Model, f::And, memo) = _memo(m, f.left, memo) .& _memo(m, f.right, memo)
_sat(m::Model, f::Or, memo) = _memo(m, f.left, memo) .| _memo(m, f.right, memo)
function _sat(m::Model, f::Dia, memo)
    inner = _memo(m, f.arg, memo)
    out = falses(m.n)
    # pre-image through the reverse index: touch each edge at most once
    for v in 1:m.n
        inner[v] || continue
        for u in m.pred[v]
            out[u] = true
        end
    end
    out
end
function _sat(m::Model, f::Box, memo)
    inner = _memo(m, f.arg, memo)
    out = trues(m.n)
    for v in 1:m.n
        inner[v] && continue
        for u in m.pred[v]
            out[u] = false
        end
    end
    out
end

function _memo(m::Model, f::Formula, memo)
    get!(memo, f) do
        _sat(m, f, memo)
    end
end

"""
    holds(m, w, phi) -> Bool
"""
function holds(m::Model, w::Integer, phi::Formula)::Bool
    1 <= w <= m.n || throw(KripkeError("world $w outside 1:$(m.n)"))
    sat(m, phi)[w]
end

# ---------------------------------------------------------------------------
# Frame conditions.  Each returns `nothing` when the condition holds and a
# witness tuple when it fails.
# ---------------------------------------------------------------------------

_has(m::Model, u, v) = !isempty(searchsorted(m.succ[u], v))

function _reflexive(m::Model)
    for w in 1:m.n
        _has(m, w, w) || return (w,)
    end
    nothing
end
function _symmetric(m::Model)
    for u in 1:m.n, v in m.succ[u]
        _has(m, v, u) || return (u, v)
    end
    nothing
end
function _transitive(m::Model)
    for u in 1:m.n, v in m.succ[u], w in m.succ[v]
        _has(m, u, w) || return (u, v, w)
    end
    nothing
end
function _serial(m::Model)
    for w in 1:m.n
        isempty(m.succ[w]) && return (w,)
    end
    nothing
end
function _euclidean(m::Model)
    for u in 1:m.n, v in m.succ[u], w in m.succ[u]
        _has(m, v, w) || return (u, v, w)
    end
    nothing
end
# Persistence (heredity): every atom true at u stays true at each successor.
function _persistent(m::Model)
    for (p, bits) in m.val, u in 1:m.n
        bits[u] || continue
        for v in m.succ[u]
            bits[v] || return (p, u, v)
        end
    end
    nothing
end

const FRAME_CONDITIONS = Dict{Symbol,Function}(
    :reflexive => _reflexive,     # T:  box p -> p
    :symmetric => _symmetric,     # B:  p -> box dia p
    :transitive => _transitive,   # 4:  box p -> box box p
    :serial => _serial,           # D:  box p -> dia p
    :euclidean => _euclidean,     # 5:  dia p -> box dia p
    :persistent => _persistent,   # a model (not frame) condition
)

is_reflexive(m::Model) = _reflexive(m) === nothing
is_symmetric(m::Model) = _symmetric(m) === nothing
is_transitive(m::Model) = _transitive(m) === nothing
is_serial(m::Model) = _serial(m) === nothing
is_euclidean(m::Model) = _euclidean(m) === nothing
is_persistent(m::Model) = _persistent(m) === nothing

"""
    check_frame(m, conditions) -> m

Throw `FrameViolation` (with a witness) on the first declared condition the
model breaks; an unknown condition name is a `KripkeError`.
"""
function check_frame(m::Model, conditions)
    for c in conditions
        f = get(FRAME_CONDITIONS, Symbol(c), nothing)
        f === nothing && throw(KripkeError("unknown frame condition $c"))
        w = f(m)
        w === nothing || throw(FrameViolation(Symbol(c), w))
    end
    m
end

# ---------------------------------------------------------------------------
# Bisimulation: coarsest partition by signature refinement.
# ---------------------------------------------------------------------------

"""
    bisimulation_classes(m) -> Vector{Int}

`cls[w]` is the class of world `w` under the largest bisimulation on `m`
(classes numbered `1:k` in order of first appearance).  Naive refinement:
at most `|W|` rounds of `O(|W| + |R|)` signature work each.
"""
function bisimulation_classes(m::Model)::Vector{Int}
    atoms = sort!(collect(keys(m.val)))
    cls = _number([[m.val[p][w] for p in atoms] for w in 1:m.n])
    while true
        sigs = [(cls[w], sort!(unique!([cls[v] for v in m.succ[w]]))) for w in 1:m.n]
        next = _number(sigs)
        maximum(next; init = 0) == maximum(cls; init = 0) && return next
        cls = next
    end
end

function _number(keys_)
    ids = Dict{Any,Int}()
    [get!(ids, k, length(ids) + 1) for k in keys_]
end

"""
    quotient(m) -> (q, cls)

The bisimulation quotient of `m` and the map `cls` from worlds of `m` to
worlds of `q`.  For every formula `phi` and world `w`:
`holds(m, w, phi) == holds(q, cls[w], phi)`.
"""
function quotient(m::Model)
    cls = bisimulation_classes(m)
    k = maximum(cls; init = 0)
    edges = Tuple{Int,Int}[]
    for u in 1:m.n, v in m.succ[u]
        push!(edges, (cls[u], cls[v]))
    end
    val = Dict{Symbol,Vector{Int}}()
    for (p, bits) in m.val
        val[p] = unique!([cls[w] for w in 1:m.n if bits[w]])
    end
    (Model(k, edges, val), cls)
end

end # module Kripke
