# SPDX-License-Identifier: MPL-2.0
#
# Tests for the Kripke core (docs/kripke-store-design.adoc).
# Run:  julia server/kripke/test_kripke.jl     (standard library only)

using Test
using Random

include(joinpath(@__DIR__, "Kripke.jl"))
using .Kripke

p, q = Atom(:p), Atom(:q)

# Reference semantics, written directly from the definition and sharing no
# code with `sat`: used as the oracle for the labelling checker.
function ref(m, w, f)
    f isa Top && return true
    f isa Atom && return m.val[f.name][w]
    f isa Not && return !ref(m, w, f.arg)
    f isa And && return ref(m, w, f.left) && ref(m, w, f.right)
    f isa Or && return ref(m, w, f.left) || ref(m, w, f.right)
    f isa Box && return all(v -> ref(m, v, f.arg), m.succ[w])
    f isa Dia && return any(v -> ref(m, v, f.arg), m.succ[w])
    error("unreachable")
end

function random_formula(rng, depth)
    depth == 0 && return rand(rng, (p, q, Top()))
    k = rand(rng, 1:6)
    k == 1 && return Not(random_formula(rng, depth - 1))
    k == 2 && return And(random_formula(rng, depth - 1), random_formula(rng, depth - 1))
    k == 3 && return Or(random_formula(rng, depth - 1), random_formula(rng, depth - 1))
    k == 4 && return Box(random_formula(rng, depth - 1))
    k == 5 && return Dia(random_formula(rng, depth - 1))
    rand(rng, (p, q))
end

function random_model(rng, n; density = 0.25)
    edges = [(u, v) for u in 1:n for v in 1:n if rand(rng) < density]
    Model(n, edges, Dict(:p => [w for w in 1:n if rand(rng, Bool)],
                         :q => [w for w in 1:n if rand(rng, Bool)]))
end

@testset "Kripke core" begin

    @testset "box and diamond on a hand-built model" begin
        # 1 -> 2 -> 3, 1 -> 3; p at {2,3}; q at {3}; world 3 is a dead end.
        m = Model(3, [(1, 2), (2, 3), (1, 3)], Dict(:p => [2, 3], :q => [3]))
        @test sat(m, Box(p)) == BitVector([true, true, true])     # 3: vacuous
        @test sat(m, Dia(p)) == BitVector([true, true, false])    # 3: no successor
        @test sat(m, Box(q)) == BitVector([false, true, true])
        @test sat(m, Dia(Dia(q))) == BitVector([true, false, false])
        @test holds(m, 3, Box(Bottom()))          # dead end sees box-false
        @test !holds(m, 1, Box(Bottom()))
        @test !holds(m, 3, Dia(Top()))
        @test nworlds(m) == 3 && nedges(m) == 3
    end

    @testset "checker agrees with the definition; box/diamond duality" begin
        rng = MersenneTwister(20261225)
        for _ in 1:200
            m = random_model(rng, rand(rng, 1:8))
            f = random_formula(rng, rand(rng, 0:4))
            ext = sat(m, f)
            @test all(ext[w] == ref(m, w, f) for w in 1:nworlds(m))
            @test sat(m, Box(f)) == sat(m, Not(Dia(Not(f))))
        end
    end

    @testset "frame conditions" begin
        chain = Model(3, [(1, 2), (2, 3)], Dict(:p => [1]))
        @test !is_reflexive(chain) && !is_symmetric(chain)
        @test !is_transitive(chain) && !is_serial(chain) && !is_euclidean(chain)
        s5 = Model(2, [(1, 1), (1, 2), (2, 1), (2, 2)], Dict(:p => [1]))
        @test is_reflexive(s5) && is_symmetric(s5) && is_transitive(s5)
        @test is_serial(s5) && is_euclidean(s5)
        @test check_frame(s5, [:reflexive, :symmetric, :transitive]) === s5

        # Negative: each violation is reported with its witness.
        err = try check_frame(chain, [:transitive]); nothing catch e; e end
        @test err isa FrameViolation && err.condition == :transitive
        @test err.witness == (1, 2, 3)
        @test_throws FrameViolation check_frame(chain, [:reflexive])
        @test_throws FrameViolation check_frame(chain, [:serial])
        @test_throws KripkeError check_frame(chain, [:no_such_condition])

        # The modal axiom really fails where the frame condition fails:
        # T (box p -> p) fails on the irreflexive chain at the dead end, world 3
        # (box p holds vacuously, p does not).
        @test !holds(chain, 3, Implies(Box(p), p))
        @test holds(chain, 2, Implies(Box(p), p))
        # ... and holds everywhere on reflexive frames, whatever the valuation.
        rng = MersenneTwister(7)
        for _ in 1:50
            n = rand(rng, 1:6)
            m0 = random_model(rng, n)
            edges = [(u, v) for u in 1:n for v in m0.succ[u]]
            m = Model(n, vcat(edges, [(w, w) for w in 1:n]),
                      Dict(:p => findall(m0.val[:p]), :q => findall(m0.val[:q])))
            f = random_formula(rng, 3)
            @test all(sat(m, Implies(Box(f), f)))
        end
    end

    @testset "persistence" begin
        up = Model(3, [(1, 2), (2, 3)], Dict(:p => [2, 3]))
        @test is_persistent(up)
        down = Model(3, [(1, 2), (2, 3)], Dict(:p => [1, 2]))
        @test !is_persistent(down)
        err = try check_frame(down, [:persistent]); nothing catch e; e end
        @test err isa FrameViolation && err.witness == (:p, 2, 3)
    end

    @testset "bisimulation quotient keeps every answer" begin
        # An infinite-looking unravelling folded back: a 4-cycle of
        # alternating p / not-p worlds is bisimilar to a 2-cycle.
        c4 = Model(4, [(1, 2), (2, 3), (3, 4), (4, 1)], Dict(:p => [1, 3]))
        qm, cls = quotient(c4)
        @test nworlds(qm) == 2
        @test cls[1] == cls[3] && cls[2] == cls[4] && cls[1] != cls[2]

        rng = MersenneTwister(42)
        shrunk = 0
        for _ in 1:200
            m = random_model(rng, rand(rng, 1:9); density = 0.2)
            qm, cls = quotient(m)
            shrunk += nworlds(qm) < nworlds(m)
            for _ in 1:10
                f = random_formula(rng, rand(rng, 0:4))
                a, b = sat(m, f), sat(qm, f)
                @test all(a[w] == b[cls[w]] for w in 1:nworlds(m))
            end
            # the quotient is minimal: quotienting again merges nothing
            qq, cls2 = quotient(qm)
            @test nworlds(qq) == nworlds(qm)
            @test cls2 == collect(1:nworlds(qm))
        end
        @test shrunk > 0     # the property was exercised on real merges
    end

    @testset "negative: non-bisimilar worlds are kept apart" begin
        # Worlds 1 and 2 agree on every atom but 1 can reach a q-world.
        m = Model(4, [(1, 3), (2, 4)], Dict(:p => [1, 2], :q => [3]))
        qm, cls = quotient(m)
        @test cls[1] != cls[2]
        @test holds(m, 1, Dia(q)) && !holds(m, 2, Dia(q))
        # Merging by valuation alone (an unsound "quotient") changes an answer:
        bad = Model(3, [(1, 2), (1, 3)], Dict(:p => [1], :q => [2]))
        @test holds(bad, 1, Dia(q)) != holds(m, 2, Dia(q))
        # Depth matters: chains of length 2 and 3 differ only at modal depth 3.
        two = Model(5, [(1, 2), (3, 4), (4, 5)], Dict(:p => Int[]))
        _, c = quotient(two)
        @test c[1] != c[3]
        @test c[2] == c[5]       # both dead ends
        @test c[1] == c[4]       # both one step from a dead end
    end

    @testset "negative: malformed input fails loudly" begin
        @test_throws KripkeError Model(2, [(1, 3)], Dict(:p => [1]))
        @test_throws KripkeError Model(2, [(0, 1)], Dict(:p => [1]))
        @test_throws KripkeError Model(2, [(1, 2)], Dict(:p => [5]))
        @test_throws KripkeError Model(-1, Tuple{Int,Int}[], Dict{Symbol,Vector{Int}}())
        m = Model(2, [(1, 2)], Dict(:p => [1]))
        @test_throws KripkeError sat(m, Dia(Atom(:unknown)))   # not silently false
        @test_throws KripkeError holds(m, 3, p)
        e = Model(0, Tuple{Int,Int}[], Dict(:p => Int[]))
        @test isempty(sat(e, Box(p))) && nworlds(quotient(e)[1]) == 0
    end

    @testset "quotient keeps the declared frame conditions" begin
        # The quotient map is a surjective bounded morphism, so the modally
        # definable conditions (T, B, 4, D, 5) survive it.
        rng = MersenneTwister(11)
        seen = Dict(c => 0 for c in (:reflexive, :symmetric, :transitive, :serial, :euclidean))
        for _ in 1:600
            n = rand(rng, 1:5)
            m = random_model(rng, n; density = rand(rng, (0.3, 0.6, 0.9)))
            if rand(rng, Bool)      # symmetric closure, to exercise B
                es = [(u, v) for u in 1:n for v in m.succ[u]]
                m = Model(n, vcat(es, [(v, u) for (u, v) in es]),
                          Dict(:p => findall(m.val[:p]), :q => findall(m.val[:q])))
            end
            qm, _ = quotient(m)
            for (c, k) in seen
                Kripke.FRAME_CONDITIONS[c](m) === nothing || continue
                seen[c] = k + 1
                @test Kripke.FRAME_CONDITIONS[c](qm) === nothing
            end
        end
        @test all(>(0), values(seen))    # every condition was exercised
    end

    @testset "persistence theorem: box-positive answers never retract" begin
        # R transitive and V persistent  =>  every formula built from
        # atoms, Top, And, Or, Box is persistent.  Dia and Not are not.
        function positive(rng, d)
            d == 0 && return rand(rng, (p, q, Top()))
            k = rand(rng, 1:3)
            k == 1 && return And(positive(rng, d - 1), positive(rng, d - 1))
            k == 2 && return Or(positive(rng, d - 1), positive(rng, d - 1))
            Box(positive(rng, d - 1))
        end
        function grow(rng, n)       # transitive order on 1:n, hereditary valuation
            reach = falses(n, n)
            for u in 1:n, v in u+1:n
                reach[u, v] = rand(rng) < 0.35
            end
            for k in 1:n, u in 1:n, v in 1:n
                reach[u, v] |= reach[u, k] & reach[k, v]
            end
            edges = [(u, v) for u in 1:n for v in 1:n if reach[u, v]]
            up(seed) = [v for v in 1:n if any(s -> s == v || reach[s, v], seed)]
            Model(n, edges, Dict(:p => up([w for w in 1:n if rand(rng) < 0.3]),
                                 :q => up([w for w in 1:n if rand(rng) < 0.3])))
        end
        rng = MersenneTwister(5)
        for _ in 1:200
            m = grow(rng, rand(rng, 1:8))
            check_frame(m, [:transitive, :persistent])
            ext = sat(m, positive(rng, rand(rng, 0:4)))
            @test all(ext[v] for u in 1:nworlds(m) if ext[u] for v in m.succ[u])
        end
        # Negative: diamond is outside the fragment and does retract.
        m = Model(2, [(1, 2)], Dict(:p => [2]))
        check_frame(m, [:transitive, :persistent])
        @test holds(m, 1, Dia(p)) && !holds(m, 2, Dia(p))
        # Negative: without persistence of V even an atom retracts.
        @test_throws FrameViolation check_frame(Model(2, [(1, 2)], Dict(:p => [1])), [:persistent])
    end
end
