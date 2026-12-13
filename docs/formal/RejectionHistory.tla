------------------------- MODULE RejectionHistory -------------------------
EXTENDS Naturals, Sequences
VARIABLES history, accepted, seen, observed, pending, rev
Writers == {1, 2, 3}
Id(w) == IF w = 3 THEN 1 ELSE w
Entries(h) == {h[i] : i \in DOMAIN h}
Init == /\ history \in {<<>>, <<0>>}
        /\ accepted = history
        /\ seen = [w \in Writers |-> <<>>]
        /\ observed = [w \in Writers |-> 0]
        /\ pending = {}
        /\ rev = 0
Read(w) == /\ w \notin pending
           /\ Id(w) \notin Entries(history)
           /\ observed' = [observed EXCEPT ![w] = rev]
           /\ seen' = [seen EXCEPT ![w] = history]
           /\ pending' = pending \cup {w}
           /\ UNCHANGED <<history, accepted, rev>>
Publish(w) == /\ w \in pending
              /\ pending' = pending \ {w}
              /\ UNCHANGED <<seen, observed>>
              /\ IF observed[w] = rev
                    THEN /\ history' = Append(seen[w], Id(w))
                         /\ accepted' = Append(accepted, Id(w))
                         /\ rev' = rev + 1
                    ELSE UNCHANGED <<history, accepted, rev>>
OtherAction == /\ rev < 3
               /\ rev' = rev + 1
               /\ UNCHANGED <<history, accepted, seen, observed, pending>>
Next == (\E w \in Writers : Read(w) \/ Publish(w)) \/ OtherAction
        \/ UNCHANGED <<history, accepted, seen, observed, pending, rev>>
NoLoss == /\ history = accepted
          /\ \A i, j \in DOMAIN history : history[i] = history[j] => i = j
=============================================================================
