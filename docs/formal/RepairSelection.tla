----------------------- MODULE RepairSelection -----------------------
EXTENDS Naturals, Sequences
VARIABLES drafts, candidateLimit, iterationLimit, phase, cursor, chosen, children
Kinds == {"equal", "edit", "invalid"}
Init ==
    /\ drafts \in [1..3 -> Kinds]
    /\ candidateLimit \in 1..3
    /\ iterationLimit \in 1..3
    /\ phase = "read" /\ cursor = 1 /\ chosen = <<>> /\ children = <<>>
Next ==
    /\ UNCHANGED <<drafts, candidateLimit, iterationLimit>>
    /\ CASE phase = "read" ->
                /\ phase' \in {"select", "refused"}
                /\ UNCHANGED <<cursor, chosen, children>>
         [] phase = "select" ->
                /\ UNCHANGED children
                /\ IF cursor > Len(drafts) \/ Len(chosen) = candidateLimit
                   THEN /\ phase' = IF chosen = <<>> THEN "refused" ELSE "run"
                        /\ UNCHANGED <<cursor, chosen>>
                   ELSE /\ UNCHANGED phase /\ cursor' = cursor + 1
                        /\ chosen' = IF drafts[cursor] = "equal" THEN chosen
                                     ELSE Append(chosen, cursor)
         [] phase = "run" ->
                LET i == chosen[Len(children)+1] IN
                /\ children' = Append(children, i)
                /\ phase' \in IF drafts[i] = "invalid" \/ Len(children') = iterationLimit
                               \/ Len(children') = Len(chosen) THEN {"done"} ELSE {"run", "stopped"}
                /\ UNCHANGED <<cursor, chosen>>
         [] OTHER -> UNCHANGED <<phase, cursor, chosen, children>>
Admission ==
    /\ Len(chosen) <= candidateLimit /\ Len(children) <= iterationLimit
    /\ children = SubSeq(chosen, 1, Len(children))
    /\ (phase = "refused" => children = <<>>)
    /\ (phase = "refused" => cursor = 1 \/ (cursor > Len(drafts) /\ chosen = <<>>))
    /\ (\A j \in 1..(Len(children)-1): drafts[children[j]] = "edit")
    /\ chosen = SelectSeq([i \in 1..(cursor-1) |-> i], LAMBDA i: drafts[i] # "equal")
    /\ (phase \in {"run", "done"} => cursor > Len(drafts) \/ Len(chosen) = candidateLimit)
    /\ (phase = "done" => Len(children) = iterationLimit \/ Len(children) = Len(chosen)
                          \/ drafts[children[Len(children)]] = "invalid")
======================================================================
