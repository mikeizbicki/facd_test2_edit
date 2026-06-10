#!/bin/bash

# These tests ensure that:
# 1. Editing files correctly places reverse dependencies into stale states.
# 2. Subsequent builds work correctly when contexts are stale.
#
# Edit tests are more subtle/difficult that rm tests because when editing,
# we change the values of the variables,
# and this can result in a file having a different set of dependencies.

source ../framework.sh
facd_start

facd_wait
curl -s http://localhost:8080/context_states | jq | dotest checkpoint1

facd_add_target 'outline.json'
facd_wait
curl -s http://localhost:8080/context_states | jq | dotest checkpoint2

echo 'test' > deps/a
facd_wait
curl -s http://localhost:8080/context_states | jq | dotest checkpoint2b

facd_add_target 'sub0003/sub0002/outline.json'
facd_wait
curl -s http://localhost:8080/context_states | jq | dotest checkpoint3

echo > sub0003/outline.json '{ "sections":
    [ {"name": "a"}
    , {"name": "b"}
    ]
}'
facd_wait
curl -s http://localhost:8080/context_states | jq | dotest checkpoint3b

facd_add_target 'final.txt'
facd_wait
# NOTE:
# The variable $LEVEL2 is modified by the echo above,
# so it now only evaluates to "1\n2"
# (without the modification, it would have evaluated to "1\n2\n3\n4").
# This means that the following two files are no longer in the dependencies
# of final.txt and will not be built:
# - sub0003/sub0002/outline.json (should be stale because it was previously built above and has not been rebuilt)
# - sub0003/sub0003/outline.json (should not exist because neither it nor any rdep has been built)
curl -s http://localhost:8080/context_states | jq | dotest checkpoint3c

touch sub0003/outline.json
facd_wait
# touching the file registers a modification with awatch;
# it changes the timestamp, but does not change the hash of the file,
# so it should not result in rdeps becoming stale;
# in general: touching a file should never affect the state of any context
curl -s http://localhost:8080/context_states | jq | dotest checkpoint3c

facd_add_target 'sub0003/outline.json'
facd_wait
# NOTE:
# the add_target does not rebuild the file because it is not stale
# results should be exactly the same
curl -s http://localhost:8080/context_states | jq | dotest checkpoint3c

#curl -X POST "http://$facd_HOST/add_target" -H "Content-Type: application/json" -d "{\"target\":\"$1\", \"overwrite\": true}"
## NOTE:
## this time we overwrote the edited file back to original;
## sub0003/sub0002/outline.json should now be in built state
## (not due to timestamp check but to to hash of contents)
cp outline.json sub0003/outline.json
facd_wait
curl -s http://localhost:8080/context_states | jq | dotest checkpoint3d

facd_add_target 'final.txt'
facd_wait
# final.txt depends on everything,
# so everything should be built at this point
curl -s http://localhost:8080/context_states | jq | dotest checkpoint4

# We perform a bunch of repeated edit/build combos
# and ensure that we always get back to the same internal state.
# Notice that loop always starts at checkpoint4 based on final.txt.
# Because this target depends on everything,
# we should always have the exact same context states independent
# of what previous states have been built/edited or the number of iterations.
for i in 1 2 3 4 5; do

    echo > sub0003/outline.json '{ "sections":
        [ {"name": "a"}
        , {"name": "b"}
        ]
    }'
    facd_wait
    # the following paths depend on sub0003/outline.json and become stale:
    # sub0003/sub0000/outline.json
    # sub0003/sub0001/outline.json
    # sub0003/sub0002/outline.json
    # sub0003/sub0003/outline.json
    # final.txt (transitive dependency)
    curl -s http://localhost:8080/context_states | jq | dotest checkpoint4a

    facd_add_target 'final.txt'
    facd_wait
    # final.txt depends on everything,
    # so everything should be built at this point;
    # but $LEVEL2 has been modified,
    # and so final.txt no longer depends on sub0003/sub0002/outline.json
    # and this file remains stale
    curl -s http://localhost:8080/context_states | jq | dotest checkpoint4a2

    echo > sub0006/outline.json '{ "sections":
        [ {"name": "a"}
        , {"name": "b"}
        ]
    }'
    facd_wait
    curl -s http://localhost:8080/context_states | jq | dotest checkpoint4b

    echo > final.txt '{ "sections":
        [ {"name": "a"}
        , {"name": "b"}
        ]
    }'
    facd_wait
    curl -s http://localhost:8080/context_states | jq | dotest checkpoint4c

    # now we build the missing stale dependency;
    # this is "weird" because the variable doesn't match,
    # but we are allowed to substitute variables with whatever we want,
    # so there is no problem
    facd_add_target 'sub0003/sub0002/outline.json'
    facd_wait
    curl -s http://localhost:8080/context_states | jq | dotest checkpoint4d

    facd_add_target 'sub0006/outline.json'
    facd_wait
    # this file was already ahead of the sub0006/*/outline.json files
    # so updating it again should not change the states of any rdeps
    curl -s http://localhost:8080/context_states | jq | dotest checkpoint4d

    # reset all files to their original values;
    # this ensures that all variables are their original values,
    # and that building final.txt will actually build everything
    cp outline.json sub0003/outline.json
    cp outline.json sub0006/outline.json
    facd_wait

    facd_add_target 'final.txt'
    facd_wait
    # final.txt depends on everything,
    # so everything should be built at this point
    curl -s http://localhost:8080/context_states | jq | dotest checkpoint4
done

finalize_tests
