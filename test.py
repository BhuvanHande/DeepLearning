import pandas as pd

data = {
    'Name': ['Rahul', 'Amit', 'Priya'],
    'Age': [21, 22, 20],
    'Marks': [85, 90, 95]
}

df = pd.DataFrame(data)
print(df)
print(pd.__version__)
