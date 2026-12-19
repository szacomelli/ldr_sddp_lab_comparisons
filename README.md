# ldr_sddp_lab_comparisons
Little repo to compare results from SDDP and LDR packages through SDDPlab and lab2ldr frameworks

## What's the idea here
The idea behind this repo is to refactor a small script of code that I created with the purpose to build, run, get results and plot comparisons of the models implemented by the Julia packages LinearDecisionRules and SDDP in a specific toy problem.

The problem with the previous script is how badly written and thought out it was. As the suggested features I wanted it to support started growing, the spaghetti also started to consume the code. Also, I want this repo to be of use not just for a specific toy problem and specific comparisons, but also to be used as a framework that could be extended to support more general stochastic programming problems and types of result analyses. For those ends, trying to model the software well will be a huge concern.

## How is the modelling going?
The modelling is going well enough, I think. 

We already created a starting point for the model of the program, covering problem definition, model configuration (LDR and SDDP), running a concrete instance of the optimizer on those and extracting the final results (covering objective values, optimization time and termination status). 

It's the most beautiful at the high-level modules, where cohesion and coupling is handled well. The more lower level module, Builder, is kinda a mess on that behalf. It has somewhat high-level entities (like RunningInstance) a little coupled with lower-level value objects (like Runnable) and methods that heavily depend on the LDR/lab2ldr and SDDPlab packages. 

I should fix it, but I'll let myself do it when the need to add functionality over there arise. For now, I'll probably just try to separate the more messy methods in "utils" Julia files, so that the user can have a better view of the interfaces they need to know in order to work with the program

Now, below is how the architecture of the program is structured until now:
- Problem: a high-level module the user should use to define the stochastic problem he wants to analyse;
- Model: a high-level module the user should use to configure the settings that they want the LDR and SDDP models to have;
- Results: a high-level module that gives the user the interface he will use to get the results after the module has ran
- Builder: a big module, that defines how the high-level entities of Problem and Model are translated to a real instance of a "runnable" JuMP model (the builder method is responsible for that), and gives the user a RunningInstance, that they will use to run the problem and get the results (that will be using the interfaces defined in Results module). The RunningInstance interface is at the end of the file;
- /tests folder: a directory containing unit tests builder functions (indirectly testing the high-level modules too). I plan on creating more tests.

And now, the things I still need to think how to approach:
- how to break the `builder.jl` file in smaller files.
- abstraction for the plots and methods for most used comparisons
- driver code to actually study problems
- code the support to CombinatorialBreakpoints in the Builder module. It is still not supported, as there is currently no translation from the high-level entity into real package code. Will probably (certainly) fork lab2ldr, and change its internals in order to work with LinearDecisionRules' `rewrite` branch.
