/* wikimusic - the free music knowledge encyclopaedia
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
*/

/// The file a reader picks, as the data URL a form can carry.
///
/// A tablature and its audio are uploaded by a page that posts a form rather
/// than by a request a script builds, so the file has to arrive as a value the
/// form holds: this reads it into a data URL and writes that into the field the
/// form submits.

const fileToBase64 = (file: File): Promise<string> => {
  return new Promise((resolve, reject) => {
    const fileReader = new FileReader()
    fileReader.readAsDataURL(file)

    fileReader.onload = () => {
      // `result' is a data URL for `readAsDataURL', which is the only reading
      // this function does.
      resolve(fileReader.result as string)
    }

    fileReader.onerror = (error) => {
      reject(error)
    }
  })
}

async function translateFileToBase64AddToInput(
  sourceInput: HTMLInputElement,
  targetInput: HTMLInputElement,
): Promise<void> {
  const file = sourceInput.files?.[0]
  if (!file) {
    return
  }
  const base64 = await fileToBase64(file)
  targetInput.setAttribute('value', base64)
}
