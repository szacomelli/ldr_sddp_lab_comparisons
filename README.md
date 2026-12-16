# ldr_sddp_lab_comparisons
Little repo to compare results from SDDP and LDR packages through SDDPlab and lab2ldr frameworks

## What's the idea here
The idea behind this repo is to refactor a small script of code that I created with the purpose to build, run, get results and plot comparisons of the models implemented by the Julia packages LinearDecisionRules and SDDP in a specific toy problem.

The problem with the previous script is how badly written and thought out it was. As the suggested features I wanted it to support started growing, the spaghetti also started to consume the code. Also, I want this repo to be of use not just for a specific toy problem and specific comparisons, but also as a framework that can be extended to support more general stochastic programming problems and types of result analyses. For those ends, trying to model the software well will be a strong concern.

## How is the modelling going?
I'm still thinking through what is the best way to model the program. As we are just concerned with LDR and SDDP, I probably won't abstract away completely the knowledges of the specific models from the code. The first thing I want to work on is the extracting of the results from the models (that may seem like a weird starting point, but it turns out that this might be the easiest place to start). For now, this is what I plan on doing:

- abstraction for the stochastic problem being studied
- abstraction for the models, with methods to set, run, and maybe cache them
- abstraction for the results, a collection of possible things we may be interested on analysing
- abstraction for the plots and methods for most used comparisons
